/// Role-based access control, mirroring ROLES_CONFIG from the prototype.
enum AppRole {
  superAdmin(
    label: 'الإدارة العليا',
    canDirectEdit: true,
    canEditLocked: true,
    canApprove: true,
    canMerge: true,
    canViewSensitive: true,
    scopeLabel: 'كامل الشجرة',
  ),
  branchSupervisor(
    label: 'مشرف فرع محدد',
    canDirectEdit: true,
    canEditLocked: false,
    canApprove: false,
    canMerge: false,
    canViewSensitive: true,
    scopeLabel: 'فرع سالم فقط',
  ),
  member(
    label: 'عضو عائلة',
    canDirectEdit: false,
    canEditLocked: false,
    canApprove: false,
    canMerge: false,
    canViewSensitive: false,
    scopeLabel: 'عرض واقتراح للمراجعة',
  );

  const AppRole({
    required this.label,
    required this.canDirectEdit,
    required this.canEditLocked,
    required this.canApprove,
    required this.canMerge,
    required this.canViewSensitive,
    required this.scopeLabel,
  });

  /// Maps the API's role string (`super_admin`, ...).
  static AppRole fromApi(String value) => switch (value) {
        'super_admin' => AppRole.superAdmin,
        'branch_supervisor' => AppRole.branchSupervisor,
        _ => AppRole.member,
      };

  String get apiValue => switch (this) {
        AppRole.superAdmin => 'super_admin',
        AppRole.branchSupervisor => 'branch_supervisor',
        AppRole.member => 'member',
      };

  final String label;
  final bool canDirectEdit;
  final bool canEditLocked;
  final bool canApprove;
  final bool canMerge;
  final bool canViewSensitive;
  final String scopeLabel;
}
