<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\OriginType;
use App\Exceptions\StaleVersionException;
use App\Http\Controllers\Controller;
use App\Http\Resources\MarriageResource;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\AuditLogger;
use App\Services\MarriageLinkGuard;
use App\Services\PersonPermissions;
use App\Services\TreeScope;
use App\Services\TreeVersion;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class MarriageController extends Controller
{
    public function store(Request $request, Person $person, PersonPermissions $perms, MarriageLinkGuard $guard, TreeVersion $versions, AuditLogger $audit): JsonResponse
    {
        $data = $request->validate([
            'wife_name' => ['required', 'string', 'max:150'],
            'wife_info' => ['nullable', 'string', 'max:2000'],
            'origin_type' => ['required', Rule::enum(OriginType::class)],
            'wife_id' => ['nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ]);

        // Marriages are not routed through review: only direct editors add them.
        $this->authorizeDirect($request, $person, $perms);
        $this->assertSeen($request, $data['wife_id'] ?? null);
        $this->assertLink($guard, $person, $data['wife_id'] ?? null, $data['origin_type'], null);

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

    /** Links (or unlinks) the wife's own record, renames her, or edits what is written about her. */
    public function update(Request $request, Marriage $marriage, PersonPermissions $perms, MarriageLinkGuard $guard, TreeVersion $versions, AuditLogger $audit): JsonResponse
    {
        $data = $request->validate([
            'version' => ['required', 'integer', 'min:1'],
            'wife_name' => ['sometimes', 'required', 'string', 'max:150'],
            'wife_info' => ['sometimes', 'nullable', 'string', 'max:2000'],
            'wife_id' => ['sometimes', 'nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ]);
        $husband = Person::query()->findOrFail($marriage->husband_id);
        $this->authorizeDirect($request, $husband, $perms);
        if (array_key_exists('wife_id', $data)) {
            // Neither the wife he is linked to now nor the new one may be out of his sight.
            $this->assertSeen($request, $marriage->wife_id);
            $this->assertSeen($request, $data['wife_id']);
            $this->assertLink($guard, $husband, $data['wife_id'], $marriage->origin_type->value, $marriage->id);
        }

        $updated = DB::transaction(function () use ($request, $marriage, $data, $versions, $audit) {
            $locked = Marriage::query()->lockForUpdate()->findOrFail($marriage->id);
            if ($locked->version !== $data['version']) {
                throw new StaleVersionException;
            }
            $before = $locked->attributesToArray();
            $locked->fill(collect($data)->except('version')->all());
            $locked->version = $locked->version + 1;
            $versions->touch($locked);
            $locked->save();
            $audit->log($request->user(), 'marriage.updated', $locked, before: $before, after: $locked->attributesToArray());

            return $locked;
        });

        return (new MarriageResource($updated))->response();
    }

    private function assertSeen(Request $request, ?int $wifeId): void
    {
        if ($wifeId !== null && ! app(TreeScope::class)->sees($request->user(), $wifeId)) {
            abort(403, PersonPermissions::OUT_OF_SIGHT);
        }
    }

    private function authorizeDirect(Request $request, Person $husband, PersonPermissions $perms): void
    {
        $decision = $perms->canAddChild($request->user(), $husband);
        if (! $decision->ok) {
            abort(403, $decision->reason);
        }
        if (! $decision->direct) {
            abort(403, 'إضافة البطون متاحة للمشرفين والإدارة.');
        }
    }

    private function assertLink(MarriageLinkGuard $guard, Person $husband, ?int $wifeId, string $origin, ?int $exceptMarriageId): void
    {
        if ($wifeId === null) {
            return;
        }
        // A wife from outside the family may be linked only to a record of her own
        // that stands outside every line (no father, no mother in the tree), made so
        // she can carry her own status — like the outside husbands الربيع (68) and
        // أبو العاص (70). A woman of the family stays refused for an outside marriage.
        // Owner, 2026-12-07: رابحة عيسى معيوف, first wife of عبدالله (205).
        $wife = Person::query()->find($wifeId);
        $standalone = $wife !== null && $wife->father_id === null && $wife->mother_id === null;
        if ($origin !== OriginType::Inside->value && ! $standalone) {
            throw ValidationException::withMessages(['wife_id' => 'الربط بسجل الزوجة خاص بالزوجات من داخل العائلة.']);
        }
        $why = $guard->refusal($husband, $wifeId, $exceptMarriageId);
        if ($why !== null) {
            throw ValidationException::withMessages(['wife_id' => $why]);
        }
    }
}
