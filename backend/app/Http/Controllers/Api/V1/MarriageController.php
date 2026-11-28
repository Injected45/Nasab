<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\OriginType;
use App\Http\Controllers\Controller;
use App\Http\Resources\MarriageResource;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\AuditLogger;
use App\Services\PersonPermissions;
use App\Services\TreeVersion;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class MarriageController extends Controller
{
    public function store(Request $request, Person $person, PersonPermissions $perms, TreeVersion $versions, AuditLogger $audit): JsonResponse
    {
        $data = $request->validate([
            'wife_name' => ['required', 'string', 'max:150'],
            'origin_type' => ['required', Rule::enum(OriginType::class)],
        ]);

        // Marriages are not routed through review: only direct editors add them.
        $decision = $perms->canAddChild($request->user(), $person);
        if (! $decision->ok) {
            abort(403, $decision->reason);
        }
        if (! $decision->direct) {
            abort(403, 'إضافة البطون متاحة للمشرفين والإدارة.');
        }

        $marriage = DB::transaction(function () use ($request, $person, $data, $versions, $audit) {
            $order = (int) Marriage::query()->where('husband_id', $person->id)->lockForUpdate()->max('order') + 1;
            $m = new Marriage([...$data, 'husband_id' => $person->id, 'order' => $order]);
            $versions->touch($m);
            $m->save();
            $audit->log($request->user(), 'marriage.created', $m, after: $m->attributesToArray());

            return $m;
        });

        return (new MarriageResource($marriage))->response()->setStatusCode(201);
    }
}
