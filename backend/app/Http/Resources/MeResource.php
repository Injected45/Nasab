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
            'capabilities' => $this->role->capabilities(),
        ];
    }

    public static function scopeLabel(User $user): string
    {
        return match ($user->role) {
            Role::SuperAdmin => 'كامل الشجرة',
            Role::BranchSupervisor => $user->branchRoot
                ? 'فرع '.$user->branchRoot->first_name
                : 'لم يُحدد الفرع',
            Role::Member => 'عرض واقتراح للمراجعة',
        };
    }
}
