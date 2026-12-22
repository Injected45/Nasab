<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\MarriageResource;
use App\Http\Resources\PersonLiteResource;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\TreeScope;
use App\Services\TreeVersion;
use App\Support\ScopeSet;
use App\Support\SensitiveFields;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Collection;

/**
 * Snapshot + delta sync for the client-side tree (Design Decision D1).
 *
 * An account that sees part of the tree (TreeScope) gets only that part, and
 * a `scope` whose hash it sends back with every delta. Someone entering or
 * leaving the part (a branch moved under him, a new child, a ceiling moved)
 * changes the hash; a delta cannot bring rows that did not change themselves,
 * so a different hash answers 410 and the app reads the snapshot again.
 */
class TreeController extends Controller
{
    public function __construct(private readonly TreeVersion $versions, private readonly TreeScope $scopes) {}

    public function snapshot(Request $request): JsonResponse|Response
    {
        // Read the version before the rows: a write landing in between is
        // simply re-sent by the next delta.
        $version = $this->versions->current();
        $scope = $this->scopes->for($request->user());
        $etag = '"v'.$version.'-'.(SensitiveFields::visibleTo($request->user()) ? 's' : 'm')
            .($scope ? '-'.substr($scope->hash(), 0, 16) : '').'"';

        if ($request->header('If-None-Match') === $etag) {
            return response()->noContent(304)->setEtag(trim($etag, '"'));
        }

        return response()->json([
            'version' => $version,
            'persons' => $this->persons(Person::query()->orderBy('id')->get(), $scope, $request),
            'marriages' => $this->marriages(Marriage::query()->orderBy('id')->get(), $scope, $request),
            'scope' => $scope?->payload(),
        ])->setEtag(trim($etag, '"'));
    }

    public function changes(Request $request): JsonResponse
    {
        $data = $request->validate([
            'since' => ['required', 'integer', 'min:0'],
            'scope' => ['sometimes', 'nullable', 'string', 'max:64'],
        ]);
        $since = (int) $data['since'];
        $version = $this->versions->current();
        $scope = $this->scopes->for($request->user());
        // A device read under the account as it was (another role, another
        // part): it reads the whole tree again, without signing in again.
        $floor = max($this->versions->resetVersion(), (int) $request->user()->tree_reset_version);
        if ($since > $version || $since < $floor
            || ($scope?->hash() ?? '') !== (string) ($data['scope'] ?? '')) {
            return response()->json(['message' => 'نسخة الشجرة غير معروفة، يلزم تحميل الشجرة كاملة.'], 410);
        }

        $persons = Person::withTrashed()->where('tree_version', '>', $since)->orderBy('id')->get();
        $marriages = Marriage::withTrashed()->where('tree_version', '>', $since)->orderBy('id')->get();
        // Out of sight counts as gone: the device drops it if it has it.
        $gonePerson = fn (Person $p) => $p->trashed() || ($scope !== null && ! $scope->hasPerson($p->id));
        $goneMarriage = fn (Marriage $m) => $m->trashed() || ($scope !== null && ! $scope->hasMarriage($m->id));

        return response()->json([
            'version' => $version,
            'persons' => $this->persons($persons->reject($gonePerson)->values(), null, $request, $scope),
            'marriages' => $this->marriages($marriages->reject($goneMarriage)->values(), null, $request),
            'deleted' => [
                'persons' => $persons->filter($gonePerson)->pluck('id')->values()->all(),
                'marriages' => $marriages->filter($goneMarriage)->pluck('id')->values()->all(),
            ],
            'scope' => $scope?->payload(),
        ]);
    }

    /** [$filter]: keep only its persons; [$links]: cut the links out of it. */
    private function persons(Collection $persons, ?ScopeSet $filter, Request $request, ?ScopeSet $links = null): array
    {
        $links ??= $filter;
        if ($filter !== null) {
            $persons = $persons->filter(fn (Person $p) => $filter->hasPerson($p->id))->values();
        }
        $rows = PersonLiteResource::collection($persons)->toArray($request);

        return $links === null ? $rows : array_map(fn (array $r) => $links->row($r), $rows);
    }

    private function marriages(Collection $marriages, ?ScopeSet $filter, Request $request): array
    {
        if ($filter !== null) {
            $marriages = $marriages->filter(fn (Marriage $m) => $filter->hasMarriage($m->id))->values();
        }

        return MarriageResource::collection($marriages)->toArray($request);
    }
}
