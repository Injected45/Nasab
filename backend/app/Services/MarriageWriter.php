<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Enums\OriginType;
use App\Exceptions\StaleVersionException;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Every marriage write goes through here, as person writes go through
 * PersonWriter: a direct writer changes the tree at once; a member's wife
 * (added, or her name corrected) becomes a change request the super admin
 * approves (owner, 2026-12-23: «اظافة وتعديل اسم زوجته او زوجة ثانية»).
 */
class MarriageWriter
{
    /** What a member may not propose about a wife: her own record, and what is written about her. */
    public const DIRECT_ONLY = 'تعديل معلومات الزوجة وربطها بسجلها متاح للمشرفين والإدارة.';

    /** Deleting a wife, like deleting a name, is the super admin's. */
    public const DELETE_ADMIN_ONLY = 'حذف الزوجة من صلاحية المشرف العام فقط.';

    /** Only a wife with no children (owner, 2026-12-26). */
    public const HAS_CHILDREN = 'لا يمكن حذف هذه الزوجة لأن لها أبناء مسجّلين.';

    public function __construct(
        private readonly PersonPermissions $perms,
        private readonly MarriageLinkGuard $guard,
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
        private readonly TreeScope $scopes,
    ) {}

    /** @param array<string,mixed> $data validated fields */
    public function create(User $user, Person $husband, array $data): Marriage|ChangeRequest
    {
        $direct = $this->authorize($user, $husband);
        $this->assertSeen($user, $data['wife_id'] ?? null);
        if (! $direct) {
            $this->assertLink($husband, $data['wife_id'] ?? null, $data['origin_type'], null);

            return ChangeRequest::query()->create([
                'type' => ChangeRequestType::WifeAdd,
                'person_id' => $husband->id,
                'payload' => $data,
                'status' => ChangeRequestStatus::Pending,
                'requested_by' => $user->id,
            ]);
        }

        return $this->applyCreate($user, $husband, $data);
    }

    /** @param array<string,mixed> $data validated fields (without version) */
    public function update(User $user, Marriage $marriage, array $data, int $version): Marriage|ChangeRequest
    {
        $husband = Person::query()->findOrFail($marriage->husband_id);
        $direct = $this->authorize($user, $husband);
        if (! $direct && array_diff(array_keys($data), ['wife_name']) !== []) {
            throw new AuthorizationException(self::DIRECT_ONLY);
        }
        if (array_key_exists('wife_id', $data)) {
            // Neither the wife he is linked to now nor the new one may be out of his sight.
            $this->assertSeen($user, $marriage->wife_id);
            $this->assertSeen($user, $data['wife_id']);
            $this->assertLink($husband, $data['wife_id'], $marriage->origin_type->value, $marriage->id);
        }
        if (! $direct) {
            if ($version !== $marriage->version) {
                throw new StaleVersionException;
            }

            return ChangeRequest::query()->create([
                'type' => ChangeRequestType::WifeEdit,
                'person_id' => $husband->id,
                'payload' => ['marriage_id' => $marriage->id, ...$data],
                'base_version' => $version,
                'status' => ChangeRequestStatus::Pending,
                'requested_by' => $user->id,
            ]);
        }

        return $this->applyUpdate($user, $marriage, $data, $version);
    }

    /** Used directly by approvals, which re-check the link against the tree as it is now. */
    public function applyCreate(User $user, Person $husband, array $data): Marriage
    {
        $this->assertLink($husband, $data['wife_id'] ?? null, $data['origin_type'], null);

        return DB::transaction(function () use ($user, $husband, $data) {
            $order = (int) Marriage::query()->where('husband_id', $husband->id)->lockForUpdate()->max('order') + 1;
            $m = new Marriage([...$data, 'husband_id' => $husband->id, 'order' => $order]);
            $this->versions->touch($m);
            $m->save();
            $this->audit->log($user, 'marriage.created', $m, after: $m->attributesToArray());

            return $m;
        });
    }

    /**
     * Used directly by approvals ([$version] null: the reviewer was warned of
     * a change made since). A wife renamed takes along the record made from
     * her name: one with no parents, still bearing the old name, as the app
     * does for a direct writer (`FamilyStore.renameWife`).
     */
    public function applyUpdate(User $user, Marriage $marriage, array $data, ?int $version = null): Marriage
    {
        return DB::transaction(function () use ($user, $marriage, $data, $version) {
            $locked = Marriage::query()->lockForUpdate()->findOrFail($marriage->id);
            if ($version !== null && $locked->version !== $version) {
                throw new StaleVersionException;
            }
            $before = $locked->attributesToArray();
            $locked->fill($data);
            $locked->version = $locked->version + 1;
            $this->versions->touch($locked);
            $locked->save();
            $this->audit->log($user, 'marriage.updated', $locked, before: $before, after: $locked->attributesToArray());

            return $locked;
        });
    }

    /**
     * After an approved rename of a woman: the first part of her name where
     * she is a wife («خديجة بنت عبدالعزيز») follows it, as the app does for a
     * direct writer (`FamilyStore.renamePerson`).
     */
    public function followWifeName(User $user, Person $wife, string $old): void
    {
        $new = $wife->first_name;
        $begins = fn (string $whole, string $part) => $whole === $part || str_starts_with($whole, $part.' ');
        foreach (Marriage::query()->where('wife_id', $wife->id)->get() as $m) {
            if ($old === $new || ! $begins($m->wife_name, $old) || $begins($m->wife_name, $new)) {
                continue;
            }
            $this->applyUpdate($user, $m, ['wife_name' => $new.mb_substr($m->wife_name, mb_strlen($old))]);
        }
    }

    /** The record made from an outside wife's name is renamed with her. */
    public function followRecord(User $user, string $old, Marriage $m): void
    {
        $w = $m->wife_id === null ? null : Person::query()->find($m->wife_id);
        if ($w === null || $w->father_id !== null || $w->mother_id !== null || $w->first_name !== $old || $old === $m->wife_name) {
            return;
        }
        DB::transaction(function () use ($user, $w, $m) {
            $locked = Person::query()->lockForUpdate()->findOrFail($w->id);
            $before = $locked->attributesToArray();
            $locked->first_name = $m->wife_name;
            $locked->version = $locked->version + 1;
            $locked->updated_by = $user->id;
            $this->versions->touch($locked);
            $locked->save();
            $this->audit->log($user, 'person.updated', $locked, before: $before, after: $locked->attributesToArray());
        });
    }

    /**
     * Deletes a wife added by mistake (owner, 2026-12-26: «اجعل الحذف للزوجة
     * الغير مرتبطة بابناء فقط»): the marriage, if no child hangs on it, and
     * her own record when it was made for her alone (no parents, no other
     * husband, no children) — else it would stand in the tree as a root.
     * Both are soft-deleted, as a branch is; what was proposed about her can
     * no longer apply. Answers whether her record went too.
     */
    public function delete(User $user, Marriage $marriage): bool
    {
        if (! $user->isSuperAdmin()) {
            throw new AuthorizationException(self::DELETE_ADMIN_ONLY);
        }

        return DB::transaction(function () use ($user, $marriage) {
            $locked = Marriage::query()->lockForUpdate()->findOrFail($marriage->id);
            if (Person::query()->where('marriage_id', $locked->id)->lockForUpdate()->exists()) {
                throw ValidationException::withMessages(['marriage' => self::HAS_CHILDREN]);
            }
            $wife = $locked->wife_id === null ? null : Person::query()->lockForUpdate()->find($locked->wife_id);
            $alone = $wife !== null
                && $wife->father_id === null && $wife->mother_id === null
                && ! Marriage::query()->where('id', '!=', $locked->id)
                    ->where(fn ($q) => $q->where('wife_id', $wife->id)->orWhere('husband_id', $wife->id))->exists()
                && ! Person::query()->where(fn ($q) => $q->where('mother_id', $wife->id)->orWhere('father_id', $wife->id))->exists();

            $before = $locked->attributesToArray();
            $this->versions->touch($locked);
            $locked->save();
            $locked->delete();
            $this->audit->log($user, 'marriage.deleted', $locked, before: $before);
            if ($alone) {
                $this->versions->touch($wife);
                $wife->save();
                $wife->delete();
                $this->audit->log($user, 'person.deleted', $wife, before: ['wife_of_marriage' => $locked->id]);
            }

            ChangeRequest::query()
                ->where('status', ChangeRequestStatus::Pending)
                ->get()
                ->filter(fn (ChangeRequest $cr) => (int) ($cr->payload['marriage_id'] ?? 0) === $locked->id
                    || ($alone && $cr->person_id === $wife->id))
                ->each(fn (ChangeRequest $cr) => $cr->forceFill([
                    'status' => ChangeRequestStatus::Rejected,
                    'reviewed_by' => $user->id,
                    'reviewed_at' => now(),
                    'review_note' => 'حُذفت الزوجة من الشجرة.',
                ])->save());

            return $alone;
        });
    }

    /** True to write directly, false to propose; refuses who may do neither. */
    private function authorize(User $user, Person $husband): bool
    {
        $decision = $this->perms->canAddChild($user, $husband);
        if (! $decision->ok) {
            throw new AuthorizationException($decision->reason);
        }

        return $decision->direct;
    }

    private function assertSeen(User $user, ?int $wifeId): void
    {
        if ($wifeId !== null && ! $this->scopes->sees($user, $wifeId)) {
            throw new AuthorizationException(PersonPermissions::OUT_OF_SIGHT);
        }
    }

    private function assertLink(Person $husband, ?int $wifeId, string $origin, ?int $exceptMarriageId): void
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
        $why = $this->guard->refusal($husband, $wifeId, $exceptMarriageId);
        if ($why !== null) {
            throw ValidationException::withMessages(['wife_id' => $why]);
        }
    }
}
