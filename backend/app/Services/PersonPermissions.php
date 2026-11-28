<?php

namespace App\Services;

use App\Enums\Role;
use App\Models\Person;
use App\Models\User;
use App\Support\EditDecision;

/**
 * Server-side twin of nasab_app/lib/domain/permissions.dart. The supervisor
 * branch comes from users.branch_root_person_id, never a fixed id.
 */
class PersonPermissions
{
    public const LOCKED = 'الأصل التاريخي مقفل للإدارة العليا فقط.';

    public function __construct(private readonly LineageService $lineage) {}

    public function canModify(User $user, Person $target): EditDecision
    {
        if ($user->role === Role::SuperAdmin) {
            return EditDecision::direct();
        }
        if ($target->is_locked) {
            return EditDecision::deny(self::LOCKED);
        }
        if ($user->role === Role::BranchSupervisor) {
            return $this->inBranch($user, $target->id) ?? EditDecision::direct();
        }

        return EditDecision::queued();
    }

    /** A locked father protects his own record, not the recording of descendants. */
    public function canAddChild(User $user, Person $father): EditDecision
    {
        if ($user->role === Role::SuperAdmin) {
            return EditDecision::direct();
        }
        if ($user->role === Role::BranchSupervisor) {
            return $this->inBranch($user, $father->id) ?? EditDecision::direct();
        }

        return EditDecision::queued();
    }

    /** Editing plus moving under a new father: both ends must be in scope. */
    public function canReparent(User $user, Person $target, ?int $newFatherId): EditDecision
    {
        $base = $this->canModify($user, $target);
        if (! $base->ok || $newFatherId === $target->father_id) {
            return $base;
        }
        // Detaching cuts a whole subtree out of the tree (and out of any branch).
        if ($newFatherId === null) {
            return $user->role === Role::SuperAdmin
                ? $base
                : EditDecision::deny('فصل الشخص عن أبيه متاح للإدارة العليا فقط.');
        }
        if ($user->role === Role::BranchSupervisor) {
            return $this->inBranch($user, $newFatherId) ?? $base;
        }

        return $base;
    }

    /** Null when $personId is inside the supervisor's branch, else a denial. */
    private function inBranch(User $user, int $personId): ?EditDecision
    {
        $root = $user->branchRoot;
        if ($root === null) {
            return EditDecision::deny('لم يُحدد فرع لهذا المشرف.');
        }
        if ($this->lineage->isUnder($personId, $root->id)) {
            return null;
        }

        return EditDecision::deny('خارج نطاق الفرع المخصص لك (فرع '.$root->first_name.' فقط).');
    }
}
