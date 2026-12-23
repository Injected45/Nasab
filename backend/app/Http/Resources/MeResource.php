<?php

namespace App\Http\Resources;

use App\Enums\Role;
use App\Models\User;
use App\Services\LineageService;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin User */
class MeResource extends JsonResource
{
    public static $wrap = null;

    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'name' => $this->name,
            'phone' => $this->phone,
            'role' => $this->role->value,
            'role_label' => $this->role->label(),
            'scope_label' => self::scopeLabel($this->resource),
            'branch_root_person_id' => $this->branch_root_person_id,
            'linked_person_id' => $this->linked_person_id,
            'view_scope' => self::viewScope($this->resource),
            'view_root_person_id' => $this->view_root_person_id,
            'view_branch_person_id' => self::viewBranch($this->resource),
            'simple_ui' => (bool) $this->simple_ui,
            'capabilities' => $this->role->capabilities(),
        ];
    }

    /** As TreeScope reads it: a super admin sees everything. */
    public static function viewScope(User $user): string
    {
        return ! $user->isSuperAdmin() && $user->view_scope === 'line' ? 'line' : 'all';
    }

    /** The one of his line whose whole offspring he sees; null: his own. */
    public static function viewBranch(User $user): ?int
    {
        return self::viewScope($user) === 'line' ? $user->view_branch_person_id : null;
    }

    /**
     * The branches he sees, by how far up their ancestor is (owner,
     * 2026-12-22): the twin of AccountRules.branchWords in the app.
     */
    public static function branchWords(int $degree, ?string $name): string
    {
        return match ($degree) {
            0 => 'ذريته',
            1 => 'إخوته وفروعهم',
            2 => 'أعمامه وفروعهم',
            3 => 'أعمام أبيه وفروعهم',
            4 => 'أعمام جده وفروعهم',
            default => 'كل ذرية '.($name ?? '؟'),
        };
    }

    /** What the account sees, and where it adds when that is not its own branch. */
    public static function scopeLabel(User $user): string
    {
        if ($user->role === Role::SuperAdmin) {
            return 'كامل الشجرة';
        }
        $view = match (true) {
            self::viewScope($user) === 'all' => 'يرى الشجرة كاملة',
            $user->view_root_person_id === $user->linked_person_id => 'يرى نفسه وذريته',
            default => 'يرى نسبه حتى '.($user->viewRoot?->first_name ?? '؟').' و'.self::branchOf($user),
        };
        $branch = $user->branch_root_person_id;
        if ($branch !== null && $branch !== $user->linked_person_id) {
            $view .= ' • فرع '.($user->branchRoot?->first_name ?? '؟');
        }

        return $view;
    }

    /** As TreeScope finds it: on his line up to the ceiling, or his own. */
    private static function branchOf(User $user): string
    {
        $wide = self::viewBranch($user);
        if ($wide === null || $user->linked_person_id === null) {
            return self::branchWords(0, null);
        }
        $up = app(LineageService::class)->ancestorIds($user->linked_person_id);
        $ceiling = array_search($user->view_root_person_id, $up, true);
        $degree = array_search($wide, $up, true);

        return $ceiling === false || $degree === false || $degree > $ceiling
            ? self::branchWords(0, null)
            : self::branchWords($degree, $user->viewBranch?->first_name);
    }
}
