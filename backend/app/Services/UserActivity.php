<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Event;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Illuminate\Support\Collection;

/**
 * What one account did, newest first: its direct writes (audit log), the
 * changes it proposed for approval (which are logged under the reviewer once
 * approved) and the events it posted. Field names only, never their values:
 * the log holds private fields.
 */
class UserActivity
{
    public const LIMIT = 100;

    private const NOT_FIELDS = ['id', 'version', 'tree_version', 'updated_by', 'created_by', 'deleted_at'];

    /** @return array{data: list<array<string,mixed>>, meta: array<string,mixed>} */
    public function for(User $user): array
    {
        $logs = AuditLog::query()->where('user_id', $user->id)->orderByDesc('id')->limit(self::LIMIT)->get();
        $requests = ChangeRequest::query()->where('requested_by', $user->id)->orderByDesc('id')->limit(self::LIMIT)->get();
        $events = Event::query()->where('created_by', $user->id)->orderByDesc('id')->limit(self::LIMIT)->get();

        $marriages = Marriage::withTrashed()
            ->findMany($logs->where('subject_type', 'marriage')->pluck('subject_id'))->keyBy('id');
        $reviewed = ChangeRequest::query()
            ->findMany($logs->where('subject_type', 'change_request')->pluck('subject_id'))->keyBy('id');
        $accounts = User::query()->findMany($logs->where('subject_type', 'user')->pluck('subject_id'))->keyBy('id');

        $personIds = collect()
            ->merge($logs->where('subject_type', 'person')->pluck('subject_id'))
            ->merge($marriages->pluck('husband_id'))
            ->merge($reviewed->map(fn (ChangeRequest $cr) => $this->requestPerson($cr)))
            ->merge($requests->map(fn (ChangeRequest $cr) => $this->requestPerson($cr)))
            ->filter()->unique()->values();
        $names = $this->names($personIds);
        // The parents of children proposed and not yet in the tree.
        $parents = Person::withTrashed()
            ->findMany($requests->map(fn (ChangeRequest $cr) => $this->proposedParent($cr))->filter()->unique()->values())
            ->keyBy('id');

        $items = collect();
        foreach ($logs as $log) {
            $personId = match ($log->subject_type) {
                'person' => $log->subject_id,
                'marriage' => $marriages->get($log->subject_id)?->husband_id,
                'change_request' => $reviewed->has($log->subject_id) ? $this->requestPerson($reviewed[$log->subject_id]) : null,
                default => null,
            };
            $items->push($this->item($log->action, $log->created_at, [
                'person_id' => $personId,
                'person_name' => $personId !== null
                    ? $names->get($personId)
                    : ($log->subject_type === 'user' ? $accounts->get($log->subject_id)?->name : null),
                'fields' => $this->changed($log->before, $log->after),
            ]));
        }
        foreach ($requests as $cr) {
            $personId = $this->requestPerson($cr);
            $items->push($this->item('request.'.$cr->type->value, $cr->created_at, [
                'person_id' => $personId,
                // A new child has no record until the request is approved.
                'person_name' => $names->get($personId) ?? $this->proposedName($cr, $parents),
                'fields' => $cr->type->value === 'edit' ? array_keys($cr->payload) : [],
                'status' => $cr->status->value,
                'note' => $cr->review_note,
            ]));
        }
        foreach ($events as $event) {
            $items->push($this->item('event.posted', $event->created_at, ['detail' => $event->title]));
        }

        return [
            'data' => $items->sortByDesc('created_at')->take(self::LIMIT)->values()->all(),
            'meta' => $this->totals($user),
        ];
    }

    /**
     * Whole-history counts: what reached the tree (directly or by approval of
     * this account's request), what still waits, and whether the list is cut.
     */
    private function totals(User $user): array
    {
        $logs = AuditLog::query()->where('user_id', $user->id);
        $requests = ChangeRequest::query()->where('requested_by', $user->id);
        $done = fn (string $action, ChangeRequestType $type) => (clone $logs)->where('action', $action)->count()
            + (clone $requests)->where('type', $type)->where('status', ChangeRequestStatus::Approved)->count();
        $all = $logs->count() + $requests->count() + Event::query()->where('created_by', $user->id)->count();

        return [
            'added' => $done('person.created', ChangeRequestType::Add),
            'edited' => $done('person.updated', ChangeRequestType::Edit),
            'pending' => (clone $requests)->where('status', ChangeRequestStatus::Pending)->count(),
            'truncated' => $all > self::LIMIT,
        ];
    }

    private function item(string $action, mixed $at, array $data): array
    {
        return [
            'action' => $action,
            'person_id' => null,
            'person_name' => null,
            'fields' => [],
            'status' => null,
            'note' => null,
            'detail' => null,
            ...$data,
            'created_at' => $at?->toIso8601String(),
        ];
    }

    private function requestPerson(ChangeRequest $cr): ?int
    {
        return $cr->resulting_person_id ?? $cr->person_id;
    }

    private function proposedParent(ChangeRequest $cr): ?int
    {
        return $cr->type === ChangeRequestType::Add
            ? ($cr->payload['father_id'] ?? $cr->payload['mother_id'] ?? null)
            : null;
    }

    /** Names repeat in the tree, so a proposed child is named with his parent. */
    private function proposedName(ChangeRequest $cr, Collection $parents): ?string
    {
        $name = $cr->payload['first_name'] ?? null;
        $parent = $parents->get($this->proposedParent($cr));

        return $name === null || $parent === null
            ? $name
            : $this->join($name, $cr->payload['gender'] ?? null, $parent->first_name);
    }

    private function join(string $name, ?string $gender, string $parent): string
    {
        return $name.($gender === 'female' ? ' بنت ' : ' بن ').$parent;
    }

    /** «محمد بن علي», deleted and merged records included. */
    private function names(Collection $ids): Collection
    {
        $persons = Person::withTrashed()->findMany($ids);
        $parents = Person::withTrashed()
            ->findMany($persons->map(fn (Person $p) => $p->father_id ?? $p->mother_id)->filter()->unique()->values())
            ->keyBy('id');

        return $persons->mapWithKeys(function (Person $p) use ($parents) {
            $parent = $parents->get($p->father_id ?? $p->mother_id);
            return [$p->id => $parent ? $this->join($p->first_name, $p->gender?->value, $parent->first_name) : $p->first_name];
        });
    }

    /** @return list<string> the names of the fields an update changed */
    private function changed(?array $before, ?array $after): array
    {
        if ($before === null || $after === null) {
            return [];
        }

        return array_values(array_filter(
            array_keys($after),
            fn (string $k) => ! in_array($k, self::NOT_FIELDS, true) && ($before[$k] ?? null) != $after[$k],
        ));
    }
}
