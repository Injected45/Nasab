<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\MarriageResource;
use App\Http\Resources\PersonLiteResource;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\TreeVersion;
use App\Support\SensitiveFields;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

/** Snapshot + delta sync for the client-side tree (Design Decision D1). */
class TreeController extends Controller
{
    public function __construct(private readonly TreeVersion $versions) {}

    public function snapshot(Request $request): JsonResponse|Response
    {
        // Read the version before the rows: a write landing in between is
        // simply re-sent by the next delta.
        $version = $this->versions->current();
        $etag = '"v'.$version.'-'.(SensitiveFields::visibleTo($request->user()) ? 's' : 'm').'"';

        if ($request->header('If-None-Match') === $etag) {
            return response()->noContent(304)->setEtag(trim($etag, '"'));
        }

        return response()->json([
            'version' => $version,
            'persons' => PersonLiteResource::collection(Person::query()->orderBy('id')->get())->toArray($request),
            'marriages' => MarriageResource::collection(Marriage::query()->orderBy('id')->get())->toArray($request),
        ])->setEtag(trim($etag, '"'));
    }

    public function changes(Request $request): JsonResponse
    {
        $since = (int) $request->validate(['since' => ['required', 'integer', 'min:0']])['since'];
        $version = $this->versions->current();
        if ($since > $version || $since < $this->versions->resetVersion()) {
            return response()->json(['message' => 'نسخة الشجرة غير معروفة، يلزم تحميل الشجرة كاملة.'], 410);
        }

        $persons = Person::withTrashed()->where('tree_version', '>', $since)->orderBy('id')->get();
        $marriages = Marriage::withTrashed()->where('tree_version', '>', $since)->orderBy('id')->get();

        return response()->json([
            'version' => $version,
            'persons' => PersonLiteResource::collection($persons->whereNull('deleted_at')->values())->toArray($request),
            'marriages' => MarriageResource::collection($marriages->whereNull('deleted_at')->values())->toArray($request),
            'deleted' => [
                'persons' => $persons->whereNotNull('deleted_at')->pluck('id')->values()->all(),
                'marriages' => $marriages->whereNotNull('deleted_at')->pluck('id')->values()->all(),
            ],
        ]);
    }
}
