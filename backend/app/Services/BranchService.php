<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Tree-shape operations from the app's admin tools: adding a father above
 * a root person, and deleting a person with the whole branch beneath him.
 */
class BranchService
{
    public function __construct(
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
    ) {}

    /** Creates a father above [$child] (who has none) and links them. */
    public function addFather(User $user, Person $child, string $name, ?string $nickname): Person
    {
        if ($child->father_id !== null) {
            throw ValidationException::withMessages(['first_name' => 'لهذا الاسم أب مسجل بالفعل.']);
        }

        return DB::transaction(function () use ($user, $child, $name, $nickname) {
            $father = new Person([
                'first_name' => $name,
                'nickname' => $nickname,
                'gender' => 'male',
                'is_alive' => false,
                'stage' => $child->stage,
            ]);
            $father->created_by = $user->id;
            $father->updated_by = $user->id;
            $this->versions->touch($father);
            $father->save();

            $locked = Person::query()->lockForUpdate()->findOrFail($child->id);
            $locked->father_id = $father->id;
            $locked->version++;
            $this->versions->touch($locked);
            $locked->save();

            $this->audit->log($user, 'person.created', $father, after: $father->attributesToArray());
            $this->audit->log($user, 'person.updated', $locked, before: ['father_id' => null], after: ['father_id' => $father->id]);

            return $father;
        });
    }

    /** @return list<int> [$id] and every descendant (through fathers, and
     *  through mothers for children recorded under their mother alone). */
    public function branchIds(int $id): array
    {
        $ids = [$id => true];
        $frontier = [$id];
        while ($frontier !== []) {
            $children = Person::query()
                ->where(fn ($q) => $q->whereIn('father_id', $frontier)
                    ->orWhere(fn ($q) => $q->whereNull('father_id')->whereIn('mother_id', $frontier)))
                ->pluck('id')->all();
            $frontier = array_values(array_filter($children, fn ($c) => ! isset($ids[$c])));
            foreach ($frontier as $c) {
                $ids[$c] = true;
            }
        }

        return array_keys($ids);
    }

    /**
     * Soft-deletes [$person] and the whole branch; returns how many.
     *
     * @param  list<int>|null  $known  the branch as the user saw it: someone added
     *                                 to it since is never deleted unseen
     */
    public function deleteBranch(User $user, Person $person, ?array $known = null): int
    {
        return DB::transaction(function () use ($user, $person, $known) {
            $ids = $this->branchIds($person->id);
            $added = $known === null ? 0 : count(array_diff($ids, $known));
            if ($added > 0) {
                abort(409, "أُضيف إلى هذه الذرية بعد قرارك ($added). راجعها ثم أعد الحذف.");
            }

            // Links into the branch from outside it are dropped, not followed.
            foreach (Person::query()->whereIn('mother_id', $ids)->whereNotIn('id', $ids)->lockForUpdate()->get() as $p) {
                $p->mother_id = null;
                $p->version++;
                $this->versions->touch($p);
                $p->save();
            }
            foreach (Marriage::query()->whereIn('wife_id', $ids)->whereNotIn('husband_id', $ids)->lockForUpdate()->get() as $m) {
                $m->wife_id = null;
                $m->version++;
                $this->versions->touch($m);
                $m->save();
            }
            foreach (Marriage::query()->whereIn('husband_id', $ids)->lockForUpdate()->get() as $m) {
                $this->versions->touch($m);
                $m->save();
                $m->delete();
            }
            foreach (Person::query()->whereIn('id', $ids)->lockForUpdate()->get() as $p) {
                $this->versions->touch($p);
                $p->save();
                $p->delete();
            }
            // Pending proposals about deleted people can no longer apply.
            ChangeRequest::query()
                ->where('status', ChangeRequestStatus::Pending)
                ->get()
                ->filter(fn (ChangeRequest $cr) => in_array($cr->person_id, $ids, true)
                    || in_array($cr->payload['father_id'] ?? null, $ids, true)
                    || in_array($cr->payload['mother_id'] ?? null, $ids, true))
                ->each(fn (ChangeRequest $cr) => $cr->forceFill([
                    'status' => ChangeRequestStatus::Rejected,
                    'reviewed_by' => $user->id,
                    'reviewed_at' => now(),
                    'review_note' => 'حُذف السجل من الشجرة.',
                ])->save());

            $this->audit->log($user, 'person.deleted', $person, before: ['branch' => $ids]);

            return count($ids);
        });
    }
}
