import '../models/app_role.dart';
import '../models/person.dart';
import 'genealogy.dart';

/// UI hints only: the server (backend/app/Services/PersonPermissions.php)
/// decides every write. A supervisor's branch comes from the signed-in
/// account ([branchRootId]), never a fixed id.
class EditDecision {
  const EditDecision.allow({required this.direct}) : ok = true, reason = null;
  const EditDecision.deny(this.reason) : ok = false, direct = false;

  final bool ok;

  /// true: apply immediately; false: send to the central approval queue.
  final bool direct;
  final String? reason;
}

EditDecision canModify(
  AppRole role,
  Person target,
  Genealogy g, {
  int? branchRootId,
}) {
  if (role == AppRole.superAdmin) return const EditDecision.allow(direct: true);
  if (target.isLocked && !role.canEditLocked) {
    return const EditDecision.deny('الأصل التاريخي مقفل للإدارة العليا فقط.');
  }
  if (role == AppRole.branchSupervisor) {
    return _inBranch(g, target.id, branchRootId) ??
        const EditDecision.allow(direct: true);
  }
  return const EditDecision.allow(direct: false);
}

/// Adding a child only requires the parent to be inside the role's scope;
/// a locked ancestor's record is protected, not its ability to have
/// descendants recorded.
EditDecision canAddChild(
  AppRole role,
  Person father,
  Genealogy g, {
  int? branchRootId,
}) {
  if (role == AppRole.superAdmin) return const EditDecision.allow(direct: true);
  if (role == AppRole.branchSupervisor) {
    return _inBranch(g, father.id, branchRootId) ??
        const EditDecision.allow(direct: true);
  }
  return const EditDecision.allow(direct: false);
}

/// Editing plus moving under a new parent: both ends must be in scope (the
/// twin of `canReparent` on the server).
EditDecision canReparent(
  AppRole role,
  Person target,
  int? newParentId,
  Genealogy g, {
  int? branchRootId,
}) {
  final base = canModify(role, target, g, branchRootId: branchRootId);
  if (!base.ok || newParentId == (target.fatherId ?? target.motherId)) return base;
  if (newParentId == null) {
    return role == AppRole.superAdmin
        ? base
        : const EditDecision.deny('فصل الشخص عن أبيه متاح للإدارة العليا فقط.');
  }
  if (role == AppRole.branchSupervisor) return _inBranch(g, newParentId, branchRootId) ?? base;
  return base;
}

EditDecision? _inBranch(Genealogy g, int personId, int? branchRootId) {
  final root = g.byId(branchRootId);
  if (root == null) {
    return const EditDecision.deny('لم يُحدد فرع لهذا المشرف.');
  }
  if (g.isUnder(personId, root.id)) return null;
  return EditDecision.deny(
    'خارج نطاق الفرع المخصص لك (فرع ${root.firstName} فقط).',
  );
}

/// Moves all children of [duplicateId] to [targetId], then removes the duplicate.
List<Person> mergePersons(
  List<Person> persons, {
  required int duplicateId,
  required int targetId,
}) {
  if (duplicateId == targetId) {
    throw ArgumentError('اختر سجلين مختلفين للدمج.');
  }
  final g = Genealogy(persons, const []);
  if (g.byId(duplicateId) == null || g.byId(targetId) == null) {
    throw ArgumentError('السجل غير موجود.');
  }
  if (g.isUnder(targetId, duplicateId)) {
    throw ArgumentError('لا يمكن الدمج في أحد أفراد ذرية السجل نفسه.');
  }
  return [
    for (final p in persons)
      if (p.id != duplicateId)
        p.copyWith(
          fatherId: p.fatherId == duplicateId ? targetId : p.fatherId,
          motherId: p.motherId == duplicateId ? targetId : p.motherId,
        ),
  ];
}
