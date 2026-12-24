<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Http\Controllers\Api\V1\DocumentController;
use App\Http\Controllers\Api\V1\SuggestionController;
use App\Http\Resources\ChangeRequestResource;
use App\Http\Resources\DocumentResource;
use App\Http\Resources\SuggestionResource;
use App\Http\Resources\UserResource;
use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Models\PersonImage;
use App\Models\Suggestion;
use App\Models\User;
use App\Support\SensitiveFields;
use Illuminate\Http\Request;

/**
 * Everything the app shows that is not in the tree rows, so that a device
 * without internet has it: private fields, narrations and source pictures,
 * the family's documents, requests, suggestions, and for a super admin the
 * accounts and the history.
 *
 * Each section is filtered for the viewer like the screen it feeds. One he may
 * not see is left out, and the app then drops what it holds of it. A section
 * carries a hash of its content: the app sends back the hashes it has, and
 * what did not change travels as the hash alone.
 */
class OfflinePack
{
    private const REQUESTS = 200;

    private const HISTORY_ROWS = 3000;

    /** As many as the person page shows. */
    private const HISTORY_PER_PERSON = 20;

    public function __construct(private readonly UserActivity $activity, private readonly TreeScope $scopes) {}

    /**
     * @param  array<string, string>  $known  section => hash the device holds
     * @return array<string, array{hash: string, data?: list<array<string, mixed>>}>
     */
    public function for(Request $request, array $known): array
    {
        $user = $request->user();
        // An account that sees part of the tree gets the files and phones of that part.
        $scope = $this->scopes->for($user);
        $seen = fn (array $rows) => $scope === null ? $rows : array_values(array_filter($rows, fn (array $r) => $scope->hasPerson($r['id'])));
        $sections = [
            'media' => $seen($this->media()),
            'requests' => $this->requests($request),
            'suggestions' => $this->suggestions($request),
            // Every account has them all; only the names they link to are cut to his part.
            'documents' => DocumentController::list()->map(fn ($d) => DocumentResource::row($d, $request))->all(),
        ];
        if (SensitiveFields::visibleTo($user)) {
            $sections['private'] = $seen($this->private());
        }
        if ($user->isSuperAdmin()) {
            $sections['users'] = $this->users($request);
            $sections['activity'] = $this->activities();
            $sections['history'] = $this->history();
        }

        $out = [];
        foreach ($sections as $name => $data) {
            $hash = sha1(json_encode($data, JSON_THROW_ON_ERROR));
            $out[$name] = ['hash' => $hash];
            if (($known[$name] ?? null) !== $hash) {
                $out[$name]['data'] = $data;
            }
        }

        return $out;
    }

    /** The fields a tree row never carries (see PersonLiteResource). */
    private function private(): array
    {
        return Person::query()
            ->where(fn ($q) => $q->whereNotNull('phone')->orWhereNotNull('national_id'))
            ->orderBy('id')
            ->get(['id', 'phone', 'national_id'])
            ->map(fn (Person $p) => ['id' => $p->id, 'phone' => $p->phone, 'national_id' => $p->national_id])
            ->all();
    }

    /** What each person has, without links: those expire and would change the hash. */
    private function media(): array
    {
        $images = PersonImage::query()->orderBy('id')->get()->groupBy('person_id');

        return Person::query()
            ->where(fn ($q) => $q->whereNotNull('narration_path')->orWhereIn('id', $images->keys()))
            ->orderBy('id')
            ->get()
            ->map(fn (Person $p) => [
                'id' => $p->id,
                'narration' => $p->narration_path === null ? null : [
                    // Tells a replaced recording from the one the device has.
                    'key' => substr(sha1($p->narration_path), 0, 16),
                    'ext' => pathinfo($p->narration_path, PATHINFO_EXTENSION),
                    'title' => $p->narration_title,
                    'duration_sec' => $p->narration_duration_sec,
                ],
                'images' => $images->get($p->id, collect())
                    ->map(fn (PersonImage $i) => ['id' => $i->id, 'title' => $i->title])->values()->all(),
            ])
            ->all();
    }

    /** As `GET /change-requests`: an approver what waits, anyone else his own. */
    private function requests(Request $request): array
    {
        $user = $request->user();
        $approver = $user->role->capabilities()['approve'];

        return ChangeRequest::query()
            ->with('requester')
            ->when($approver, fn ($q) => $q->where('status', ChangeRequestStatus::Pending))
            ->when(! $approver, fn ($q) => $q->where('requested_by', $user->id))
            ->orderBy('id')
            ->limit(self::REQUESTS)
            ->get()
            ->map(fn (ChangeRequest $cr) => (new ChangeRequestResource($cr))->toArray($request))
            ->all();
    }

    /** As `GET /suggestions`: a super admin all of them, anyone else his own. */
    private function suggestions(Request $request): array
    {
        return SuggestionController::listFor($request->user())
            ->map(fn (Suggestion $s) => (new SuggestionResource($s))->toArray($request))
            ->all();
    }

    private function users(Request $request): array
    {
        return User::query()->whereNull('removed_at')->with(['branchRoot', 'viewRoot', 'viewBranch'])->orderBy('name')->get()
            ->map(fn (User $u) => (new UserResource($u))->toArray($request))
            ->all();
    }

    private function activities(): array
    {
        return User::query()->whereNull('removed_at')->orderBy('id')->get()
            ->map(fn (User $u) => ['user_id' => $u->id, ...$this->activity->for($u)])
            ->filter(fn (array $a) => $a['data'] !== [])
            ->values()
            ->all();
    }

    /** Who changed which fields of a person, newest first; never the values. */
    private function history(): array
    {
        return AuditLog::query()
            ->with('user:id,name')
            ->where('subject_type', 'person')
            ->orderByDesc('id')
            ->limit(self::HISTORY_ROWS)
            ->get()
            ->groupBy('subject_id')
            ->map(fn ($rows, $personId) => [
                'person_id' => (int) $personId,
                'data' => $rows->take(self::HISTORY_PER_PERSON)->map(fn (AuditLog $log) => [
                    'action' => $log->action,
                    'user' => $log->user ? ['id' => $log->user->id, 'name' => $log->user->name] : null,
                    'fields' => $log->changedFields(),
                    'created_at' => $log->created_at?->toIso8601String(),
                ])->values()->all(),
            ])
            ->values()
            ->all();
    }
}
