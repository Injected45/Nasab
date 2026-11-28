import 'package:flutter_test/flutter_test.dart';
import 'fixtures/seed_data.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/domain/permissions.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  final g = Genealogy(seedPersons, seedMarriages);
  Person person(int id) => g.byId(id)!;

  test('super admin edits anything directly', () {
    final d = canModify(AppRole.superAdmin, person(1), g);
    expect(d.ok, isTrue);
    expect(d.direct, isTrue);
  });

  test('locked ancestors refused for non-admins', () {
    final d = canModify(AppRole.branchSupervisor, person(4), g, branchRootId: 4);
    expect(d.ok, isFalse);
    expect(d.reason, 'الأصل التاريخي مقفل للإدارة العليا فقط.');
    expect(canModify(AppRole.member, person(3), g).ok, isFalse);
  });

  test('supervisor restricted to Salim branch', () {
    expect(canModify(AppRole.branchSupervisor, person(7), g, branchRootId: 4).direct, isTrue);
    final out = canModify(AppRole.branchSupervisor, person(9), g, branchRootId: 4);
    expect(out.ok, isFalse);
    expect(out.reason, 'خارج نطاق الفرع المخصص لك (فرع سالم فقط).');
  });

  test('supervisor branch comes from the account, not a fixed id', () {
    expect(canModify(AppRole.branchSupervisor, person(9), g, branchRootId: 5).direct, isTrue);
    expect(canModify(AppRole.branchSupervisor, person(7), g, branchRootId: 5).reason, 'خارج نطاق الفرع المخصص لك (فرع مختار فقط).');
    expect(canModify(AppRole.branchSupervisor, person(7), g).ok, isFalse);
  });

  test('member may propose but not edit directly', () {
    final d = canModify(AppRole.member, person(9), g);
    expect(d.ok, isTrue);
    expect(d.direct, isFalse);
  });

  test('mergePersons re-parents children and drops duplicate', () {
    final withChild = [
      ...seedPersons,
      seedPersons[5].copyWith(id: 50, firstName: 'ابن المكرر', fatherId: 10),
    ];
    final merged = mergePersons(withChild, duplicateId: 10, targetId: 4);
    expect(merged.any((p) => p.id == 10), isFalse);
    expect(merged.firstWhere((p) => p.id == 50).fatherId, 4);
    expect(merged.length, withChild.length - 1);
  });

  test('mergePersons rejects same id and unknown ids', () {
    expect(() => mergePersons(seedPersons, duplicateId: 4, targetId: 4), throwsArgumentError);
    expect(() => mergePersons(seedPersons, duplicateId: 99, targetId: 4), throwsArgumentError);
  });

  test('mergePersons refuses merging into own descendant', () {
    expect(() => mergePersons(seedPersons, duplicateId: 4, targetId: 7), throwsArgumentError);
  });

  test('canAddChild: supervisor may add under locked Salim, not outside branch', () {
    expect(canAddChild(AppRole.branchSupervisor, person(4), g, branchRootId: 4).direct, isTrue);
    expect(canAddChild(AppRole.branchSupervisor, person(5), g, branchRootId: 4).ok, isFalse);
    expect(canAddChild(AppRole.member, person(4), g).direct, isFalse);
  });
}
