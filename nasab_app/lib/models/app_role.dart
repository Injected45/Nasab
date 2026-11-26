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

  final String label;
  final bool canDirectEdit;
  final bool canEditLocked;
  final bool canApprove;
  final bool canMerge;
  final bool canViewSensitive;
  final String scopeLabel;
}
