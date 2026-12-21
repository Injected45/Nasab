import 'package:flutter_test/flutter_test.dart';
import 'fixtures/sample_data.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/domain/permissions.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  final g = Genealogy(samplePersons, sampleMarriages);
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

  test('member may propose but not edit directly', () {
    final d = canModify(AppRole.member, person(9), g);
    expect(d.ok, isTrue);
    expect(d.direct, isFalse);
  });

  test('mergePersons re-parents children and drops duplicate', () {
    final withChild = [
      ...samplePersons,
      samplePersons[5].copyWith(id: 50, firstName: 'ابن المكرر', fatherId: 10),
    ];
    final merged = mergePersons(withChild, duplicateId: 10, targetId: 4);
    expect(merged.any((p) => p.id == 10), isFalse);
    expect(merged.firstWhere((p) => p.id == 50).fatherId, 4);
    expect(merged.length, withChild.length - 1);
  });

  test('mergePersons rejects same id and unknown ids', () {
    expect(
      () => mergePersons(samplePersons, duplicateId: 4, targetId: 4),
      throwsArgumentError,
    );
    expect(
      () => mergePersons(samplePersons, duplicateId: 99, targetId: 4),
      throwsArgumentError,
    );
  });

  test('mergePersons refuses merging into own descendant', () {
    expect(
      () => mergePersons(samplePersons, duplicateId: 4, targetId: 7),
      throwsArgumentError,
    );
  });

  test(
    'canAddChild: supervisor may add under locked Salim, not outside branch',
    () {
      expect(
        canAddChild(AppRole.branchSupervisor, person(4), g, branchRootId: 4).direct,
        isTrue,
      );
      expect(canAddChild(AppRole.branchSupervisor, person(5), g, branchRootId: 4).ok, isFalse);
      expect(canAddChild(AppRole.member, person(4), g).direct, isFalse);
    },
  );

  // Owner, 2026-12-21: a subscriber adds only in his own branch (himself and
  // his descendants), directly or through review; a viewer adds nothing.
  group('a subscriber', () {
    test('who only views changes nothing, not even under himself', () {
      for (final d in [
        canModify(AppRole.viewer, person(7), g, branchRootId: 7),
        canAddChild(AppRole.viewer, person(7), g, branchRootId: 7),
        canReparent(AppRole.viewer, person(7), 6, g, branchRootId: 7),
      ]) {
        expect((d.ok, d.reason), (false, kViewOnly));
      }
    });

    test('who adds with approval proposes in his own branch only', () {
      final mine = canAddChild(AppRole.member, person(6), g, branchRootId: 6);
      expect((mine.ok, mine.direct), (true, false), reason: 'his son, for review');
      expect(canModify(AppRole.member, person(7), g, branchRootId: 6).ok, isTrue);
      for (final d in [
        canAddChild(AppRole.member, person(9), g, branchRootId: 6),
        canModify(AppRole.member, person(9), g, branchRootId: 6),
        canAddChild(AppRole.member, person(4), g, branchRootId: 6),
      ]) {
        expect((d.ok, d.reason), (false, 'خارج نطاق الفرع المخصص لك (فرع عبدالله فقط).'), reason: 'his father and cousins');
      }
      expect(canReparent(AppRole.member, person(7), 9, g, branchRootId: 6).ok, isFalse, reason: 'moved out of his branch');
    });

    test('who adds directly does so in his branch, and nowhere else', () {
      expect(canAddChild(AppRole.branchSupervisor, person(7), g, branchRootId: 6).direct, isTrue);
      expect(canAddChild(AppRole.branchSupervisor, person(8), g, branchRootId: 6).ok, isFalse);
    });
  });
}
