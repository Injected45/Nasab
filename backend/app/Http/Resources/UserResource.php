<?php

namespace App\Http\Resources;

use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin User */
class UserResource extends JsonResource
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
            'scope_label' => MeResource::scopeLabel($this->resource),
            'is_active' => $this->is_active,
            'branch_root_person_id' => $this->branch_root_person_id,
            'linked_person_id' => $this->linked_person_id,
            'view_scope' => MeResource::viewScope($this->resource),
            'view_root_person_id' => $this->view_root_person_id,
            'view_branch_person_id' => MeResource::viewBranch($this->resource),
            'simple_ui' => (bool) $this->simple_ui,
            'last_login_at' => $this->last_login_at?->toIso8601String(),
            'first_login_at' => $this->first_login_at?->toIso8601String(),
            'last_seen_at' => $this->last_seen_at?->toIso8601String(),
        ];
    }
}
