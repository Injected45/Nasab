/// Role-based access control, mirroring backend/app/Enums/Role.php. What an
/// account sees and where it adds live on the account ([Me]), not here.
enum AppRole {
  superAdmin(
    label: 'الإدارة العليا',
    canDirectEdit: true,
    canEditLocked: true,
    canApprove: true,
    canMerge: true,
    canViewSensitive: true,
  ),

  /// Adds and edits in his own branch at once.
  branchSupervisor(
    label: 'يضيف مباشرة',
    canDirectEdit: true,
    canEditLocked: false,
    canApprove: false,
    canMerge: false,
    canViewSensitive: true,
  ),

  /// Adds and edits in his own branch through the super admin's approval.
  member(
    label: 'يضيف بموافقة الإدارة',
    canDirectEdit: false,
    canEditLocked: false,
    canApprove: false,
    canMerge: false,
    canViewSensitive: false,
  ),

  /// Sees what his account allows and changes nothing (owner, 2026-12-21).
  viewer(
    label: 'عرض فقط',
    canDirectEdit: false,
    canEditLocked: false,
    canApprove: false,
    canMerge: false,
    canViewSensitive: false,
  );

  const AppRole({
    required this.label,
    required this.canDirectEdit,
    required this.canEditLocked,
    required this.canApprove,
    required this.canMerge,
    required this.canViewSensitive,
  });

  /// Maps the API's role string (`super_admin`, ...).
  static AppRole fromApi(String value) => switch (value) {
        'super_admin' => AppRole.superAdmin,
        'branch_supervisor' => AppRole.branchSupervisor,
        'viewer' => AppRole.viewer,
        _ => AppRole.member,
      };

  String get apiValue => switch (this) {
        AppRole.superAdmin => 'super_admin',
        AppRole.branchSupervisor => 'branch_supervisor',
        AppRole.member => 'member',
        AppRole.viewer => 'viewer',
      };

  final String label;
  final bool canDirectEdit;
  final bool canEditLocked;
  final bool canApprove;
  final bool canMerge;
  final bool canViewSensitive;
}
