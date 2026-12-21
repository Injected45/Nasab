<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Exceptions\StaleVersionException;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Every person write goes through here: permission, cycle and batn checks,
 * then either a direct change (transaction + audit + tree version) or a
 * change request for central review (Design Decision D3).
 */
class PersonWriter
{
    public const CYCLE = 'لا يمكن جعل أحد الذرية أباً لجده.';

    public function __construct(
        private readonly PersonPermissions $perms,
        private readonly LineageService $lineage,
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
        private readonly TreeScope $scopes,
    ) {}

    /** An account that sees part of the tree names no one outside it. */
    private function assertSeen(User $user, array $data): void
    {
        $ids = array_filter([$data['father_id'] ?? null, $data['mother_id'] ?? null], fn ($id) => $id !== null);
        $scope = $ids === [] ? null : $this->scopes->for($user);
        foreach ($ids as $id) {
            if ($scope !== null && ! $scope->hasPerson((int) $id)) {
                throw new AuthorizationException(PersonPermissions::OUT_OF_SIGHT);
            }
        }
    }

    /** @param array<string,mixed> $data validated fields */
    public function create(User $user, array $data): Person|ChangeRequest
    {
        $this->assertSeen($user, $data);
        // The parent he is entered under: the father, or the mother alone.
        $parentId = $data['father_id'] ?? $data['mother_id'] ?? null;
        if ($parentId === null) {
            // The first ancestor of a line: super admin only.
            if (! $user->isSuperAdmin()) {
                throw ValidationException::withMessages(['father_id' => 'يرجى اختيار الأب في السلسلة.']);
            }

            return $this->applyCreate($user, $data);
        }
        $parent = Person::query()->findOrFail($parentId);
        $decision = $this->perms->canAddChild($user, $parent);
        if (! $decision->ok) {
            throw new AuthorizationException($decision->reason);
        }

        if (! $decision->direct) {
            return ChangeRequest::query()->create([
                'type' => ChangeRequestType::Add,
                'payload' => $data,
                'status' => ChangeRequestStatus::Pending,
                'requested_by' => $user->id,
            ]);
        }

        return $this->applyCreate($user, $data);
    }

    /** @param array<string,mixed> $data validated fields (without version) */
    public function update(User $user, Person $person, array $data, int $version): Person|ChangeRequest
    {
        $this->assertSeen($user, $data);
        $newFather = array_key_exists('father_id', $data) ? $data['father_id'] : $person->father_id;
        $newMother = array_key_exists('mother_id', $data) ? $data['mother_id'] : $person->mother_id;
        // The parent that places him in the tree: father, else mother.
        $decision = $this->perms->canReparent($user, $person, $newFather ?? $newMother, $person->father_id ?? $person->mother_id);
        if (! $decision->ok) {
            throw new AuthorizationException($decision->reason);
        }
        $this->assertValidPlacement($person, $data);
        if ($version !== $person->version) {
            throw new StaleVersionException;
        }

        if (! $decision->direct) {
            return ChangeRequest::query()->create([
                'type' => ChangeRequestType::Edit,
                'person_id' => $person->id,
                'payload' => $data,
                'base_version' => $version,
                'status' => ChangeRequestStatus::Pending,
                'requested_by' => $user->id,
            ]);
        }

        return $this->applyUpdate($user, $person, $data);
    }

    /** Used directly by approvals; callers have already authorized. */
    public function applyCreate(User $user, array $data): Person
    {
        $this->assertMarriageBelongsToFather($data['marriage_id'] ?? null, $data['father_id'] ?? null);
        $this->assertNotLinkedWifeAlone($data['father_id'] ?? null, $data['mother_id'] ?? null);

        return DB::transaction(function () use ($user, $data) {
            $person = new Person(self::normalizeLife($data));
            $person->created_by = $user->id;
            $person->updated_by = $user->id;
            $this->versions->touch($person);
            $person->save();
            $this->audit->log($user, 'person.created', $person, after: $person->attributesToArray());

            return $person;
        });
    }

    /** Used directly by approvals; callers have already authorized. */
    public function applyUpdate(User $user, Person $person, array $data): Person
    {
        $this->assertValidPlacement($person, $data);

        return DB::transaction(function () use ($user, $person, $data) {
            $locked = Person::query()->lockForUpdate()->findOrFail($person->id);
            $before = $locked->attributesToArray();
            $locked->fill(self::normalizeLife([...$locked->only(['is_alive']), ...$data]));
            $locked->version = $locked->version + 1;
            $locked->updated_by = $user->id;
            $this->versions->touch($locked);
            $locked->save();
            $this->audit->log($user, 'person.updated', $locked, before: $before, after: $locked->attributesToArray());

            return $locked;
        });
    }

    private function assertValidPlacement(Person $person, array $data): void
    {
        $fatherId = array_key_exists('father_id', $data) ? $data['father_id'] : $person->father_id;
        // Approvals apply old payloads: the father may have been removed since.
        if (array_key_exists('father_id', $data) && $fatherId !== null && ! Person::query()->whereKey($fatherId)->exists()) {
            throw ValidationException::withMessages(['father_id' => 'الأب لم يعد موجوداً في الشجرة.']);
        }
        if (array_key_exists('father_id', $data) && $this->lineage->wouldCreateCycle($person->id, $fatherId)) {
            throw ValidationException::withMessages(['father_id' => self::CYCLE]);
        }
        if (array_key_exists('mother_id', $data) && $data['mother_id'] !== null) {
            if (! Person::query()->whereKey($data['mother_id'])->exists()) {
                throw ValidationException::withMessages(['mother_id' => 'الأم لم تعد موجودة في الشجرة.']);
            }
            if ($this->lineage->wouldCreateCycle($person->id, $data['mother_id'])) {
                throw ValidationException::withMessages(['mother_id' => self::CYCLE]);
            }
        }
        if (array_key_exists('mother_id', $data) && ($data['father_id'] ?? $person->father_id) === null) {
            $this->assertNotLinkedWifeAlone(null, $data['mother_id']);
        }
        if (array_key_exists('marriage_id', $data) || array_key_exists('father_id', $data)) {
            $marriageId = array_key_exists('marriage_id', $data) ? $data['marriage_id'] : $person->marriage_id;
            $this->assertMarriageBelongsToFather($marriageId, $fatherId);
        }
    }

    /**
     * A wife whose record is linked to her husband's batn already shows his children
     * on her page, so a child is never recorded again under her alone.
     */
    private function assertNotLinkedWifeAlone(?int $fatherId, ?int $motherId): void
    {
        if ($fatherId !== null || $motherId === null) {
            return;
        }
        if (Marriage::query()->where('wife_id', $motherId)->exists()) {
            throw ValidationException::withMessages(['mother_id' => 'هذه الزوجة مرتبطة ببطن زوجها: أضف الابن تحت أبيه في بطنها، فيظهر عندها تلقائيًا بلا تكرار.']);
        }
    }

    private function assertMarriageBelongsToFather(?int $marriageId, ?int $fatherId): void
    {
        if ($marriageId === null) {
            return;
        }
        $ok = $fatherId !== null && Marriage::query()->whereKey($marriageId)->where('husband_id', $fatherId)->exists();
        if (! $ok) {
            throw ValidationException::withMessages(['marriage_id' => 'البطن المختار لا يتبع الأب المحدد.']);
        }
    }

    /** The living have no death year or burial place. */
    private static function normalizeLife(array $data): array
    {
        if (($data['is_alive'] ?? true) === true) {
            $data['death_year'] = null;
            $data['burial_place'] = null;
        }

        return $data;
    }
}
