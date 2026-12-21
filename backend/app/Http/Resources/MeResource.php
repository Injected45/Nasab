<?php

namespace App\Http\Resources;

use App\Enums\Role;
use App\Models\User;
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
            'capabilities' => $this->role->capabilities(),
        ];
    }

    /** As TreeScope reads it: a super admin sees everything. */
    public static function viewScope(User $user): string
    {
        return ! $user->isSuperAdmin() && $user->view_scope === 'line' ? 'line' : 'all';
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
            default => 'يرى نسبه حتى '.($user->viewRoot?->first_name ?? '؟').' وذريته',
        };
        $branch = $user->branch_root_person_id;
        if ($branch !== null && $branch !== $user->linked_person_id) {
            $view .= ' • فرع '.($user->branchRoot?->first_name ?? '؟');
        }

        return $view;
    }
}
