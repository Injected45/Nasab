<?php

namespace App\Models;

use App\Enums\Role;
use Database\Factories\UserFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Laravel\Sanctum\HasApiTokens;

/**
 * @property Role $role
 * @property ?int $branch_root_person_id
 * @property ?int $linked_person_id
 * @property string $view_scope 'all', or 'line': his line up to view_root_person_id and his descendants (TreeScope)
 * @property ?int $view_root_person_id
 * @property ?int $view_branch_person_id one of his line up to the ceiling whose whole offspring he sees too; null: his own (TreeScope)
 * @property bool $is_active
 * @property ?\Illuminate\Support\Carbon $removed_at deleted by the administration (owner, 2026-12-23): stopped, its phone emptied, out of every list; the row stays for its name on what it wrote
 * @property int $tree_reset_version deltas of this account from before it answer 410: raised when what it is changes, instead of signing it out
 */
class User extends Authenticatable
{
    /** @use HasFactory<UserFactory> */
    use HasApiTokens, HasFactory, Notifiable;

    protected $fillable = [
        'name',
        'phone',
        'email',
        'password',
        'role',
        'branch_root_person_id',
        'linked_person_id',
        'view_scope',
        'view_root_person_id',
        'view_branch_person_id',
        'simple_ui',
        'is_active',
        'last_login_at',
        'first_login_at',
        'last_seen_at',
    ];

    protected $hidden = [
        'password',
        'remember_token',
    ];

    protected function casts(): array
    {
        return [
            'email_verified_at' => 'datetime',
            'last_login_at' => 'datetime',
            'first_login_at' => 'datetime',
            'last_seen_at' => 'datetime',
            'password' => 'hashed',
            'role' => Role::class,
            'is_active' => 'boolean',
            'branch_root_person_id' => 'integer',
            'linked_person_id' => 'integer',
            'view_root_person_id' => 'integer',
            'view_branch_person_id' => 'integer',
            'tree_reset_version' => 'integer',
            'simple_ui' => 'boolean',
            'removed_at' => 'datetime',
        ];
    }

    public function viewRoot(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'view_root_person_id');
    }

    public function viewBranch(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'view_branch_person_id');
    }

    public function branchRoot(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'branch_root_person_id');
    }

    public function linkedPerson(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'linked_person_id');
    }

    public function isSuperAdmin(): bool
    {
        return $this->role === Role::SuperAdmin;
    }

    public function isSupervisor(): bool
    {
        return $this->role === Role::BranchSupervisor;
    }

    public function isMember(): bool
    {
        return $this->role === Role::Member;
    }
}
