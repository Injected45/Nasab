<?php

namespace App\Enums;

enum Role: string
{
    case SuperAdmin = 'super_admin';
    case BranchSupervisor = 'branch_supervisor';
    case Member = 'member';
    /** Sees what his account allows and changes nothing (owner, 2026-12-21). */
    case Viewer = 'viewer';

    public function label(): string
    {
        return match ($this) {
            self::SuperAdmin => 'الإدارة العليا',
            self::BranchSupervisor => 'يضيف مباشرة',
            self::Member => 'يضيف بموافقة الإدارة',
            self::Viewer => 'عرض فقط',
        };
    }

    /** Capability flags, mirroring nasab_app/lib/models/app_role.dart. */
    public function capabilities(): array
    {
        return match ($this) {
            self::SuperAdmin => ['direct_edit' => true, 'edit_locked' => true, 'approve' => true, 'merge' => true, 'view_sensitive' => true],
            self::BranchSupervisor => ['direct_edit' => true, 'edit_locked' => false, 'approve' => false, 'merge' => false, 'view_sensitive' => true],
            self::Member, self::Viewer => ['direct_edit' => false, 'edit_locked' => false, 'approve' => false, 'merge' => false, 'view_sensitive' => false],
        };
    }
}
