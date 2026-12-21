<?php

namespace App\Services;

use App\Enums\Role;
use App\Models\Person;
use App\Models\User;
use App\Support\EditDecision;

/**
 * Server-side twin of nasab_app/lib/domain/permissions.dart. The branch comes
 * from users.branch_root_person_id, never a fixed id: an account linked to a
 * person in the tree adds and edits in his own branch (him and his
 * descendants), directly (branch_supervisor) or through review (member). A
 * viewer changes nothing.
 */
class PersonPermissions
{
    public const LOCKED = 'الأصل التاريخي مقفل للإدارة العليا فقط.';

    public const VIEW_ONLY = 'صلاحيتك عرض فقط.';

    public const OUT_OF_SIGHT = 'هذا الاسم خارج ما يُسمح لك برؤيته.';

    public function __construct(private readonly LineageService $lineage) {}

    public function canModify(User $user, Person $target): EditDecision
    {
        if ($user->role === Role::SuperAdmin) {
            return EditDecision::direct();
        }
        if ($user->role === Role::Viewer) {
            return EditDecision::deny(self::VIEW_ONLY);
        }
        if ($target->is_locked) {
            return EditDecision::deny(self::LOCKED);
        }

        return $this->inScope($user, $target->id);
    }

    /** A locked father protects his own record, not the recording of descendants. */
    public function canAddChild(User $user, Person $father): EditDecision
    {
        if ($user->role === Role::SuperAdmin) {
            return EditDecision::direct();
        }
        if ($user->role === Role::Viewer) {
            return EditDecision::deny(self::VIEW_ONLY);
        }

        return $this->inScope($user, $father->id);
    }

    /**
     * Editing plus moving under a new parent (father, or mother alone): both
     * ends must be in scope. [$currentParentId] defaults to the father.
     */
    public function canReparent(User $user, Person $target, ?int $newFatherId, ?int $currentParentId = null): EditDecision
    {
        $base = $this->canModify($user, $target);
        $current = func_num_args() >= 4 ? $currentParentId : $target->father_id;
        if (! $base->ok || $newFatherId === $current) {
            return $base;
        }
        // Detaching cuts a whole subtree out of the tree (and out of any branch).
        if ($user->role === Role::SuperAdmin) {
            return $base;
        }
        if ($newFatherId === null) {
            return EditDecision::deny('فصل الشخص عن أبيه متاح للإدارة العليا فقط.');
        }

        return $this->inBranch($user, $newFatherId) ?? $base;
    }

    /** Direct for a supervisor, through review for a member, inside his branch. */
    private function inScope(User $user, int $personId): EditDecision
    {
        $denied = $this->inBranch($user, $personId);
        if ($denied !== null) {
            return $denied;
        }

        return $user->role === Role::BranchSupervisor ? EditDecision::direct() : EditDecision::queued();
    }

    /**
     * Null when $personId is inside the account's branch, else a denial. A
     * member without a branch (an account from before branches were given to
     * members) proposes anywhere: every proposal waits for the super admin.
     */
    private function inBranch(User $user, int $personId): ?EditDecision
    {
        if ($user->role === Role::Member && $user->branch_root_person_id === null) {
            return null;
        }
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
