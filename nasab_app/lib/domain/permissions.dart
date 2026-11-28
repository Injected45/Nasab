import '../models/app_role.dart';
import '../models/person.dart';
import 'genealogy.dart';

/// The branch a [AppRole.branchSupervisor] is scoped to (سالم).
const kSupervisorBranchRootId = 4;

class EditDecision {
  const EditDecision.allow({required this.direct}) : ok = true, reason = null;
  const EditDecision.deny(this.reason) : ok = false, direct = false;

  final bool ok;

  /// true: apply immediately; false: send to the central approval queue.
  final bool direct;
  final String? reason;
}

EditDecision canModify(AppRole role, Person target, Genealogy g) {
  if (role == AppRole.superAdmin) return const EditDecision.allow(direct: true);
  if (target.isLocked && !role.canEditLocked) {
    return const EditDecision.deny('الأصل التاريخي مقفل للإدارة العليا فقط.');
  }
  if (role == AppRole.branchSupervisor) {
    if (!g.isUnder(target.id, kSupervisorBranchRootId)) {
      return const EditDecision.deny(
        'خارج نطاق الفرع المخصص لك (فرع سالم فقط).',
      );
    }
    return const EditDecision.allow(direct: true);
  }
  return const EditDecision.allow(direct: false);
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

/// Adding a child only requires the father to be inside the role's scope;
/// a locked ancestor's record is protected, not its ability to have
/// descendants recorded.
EditDecision canAddChild(AppRole role, Person father, Genealogy g) {
  if (role == AppRole.superAdmin) return const EditDecision.allow(direct: true);
  if (role == AppRole.branchSupervisor) {
    if (!g.isUnder(father.id, kSupervisorBranchRootId)) {
      return const EditDecision.deny(
        'خارج نطاق الفرع المخصص لك (فرع سالم فقط).',
      );
    }
    return const EditDecision.allow(direct: true);
  }
  return const EditDecision.allow(direct: false);
}
