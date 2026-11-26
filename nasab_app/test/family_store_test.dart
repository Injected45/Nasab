import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<FamilyStore> fresh() async => FamilyStore.load(await SharedPreferences.getInstance());

  const draft = Person(id: 0, firstName: 'يوسف', fatherId: 7);

  test('loads seed by default', () async {
    final s = await fresh();
    expect(s.persons.length, 10);
    expect(s.role, AppRole.superAdmin);
    expect(s.selectedId, 7);
  });

  test('admin adds directly with a fresh id', () async {
    final s = await fresh();
    final r = s.addPerson(draft);
    expect(r.ok, isTrue);
    expect(s.persons.length, 11);
    expect(s.persons.last.id, 11);
    expect(s.pending, isEmpty);
  });

  test('member proposals go to pending; approve publishes, reject drops', () async {
    final s = await fresh();
    s.setRole(AppRole.member);
    expect(s.addPerson(draft).message, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');
    s.addPerson(draft.copyWith(firstName: 'زيد'));
    expect(s.persons.length, 10);
    expect(s.pending.length, 2);
    s.setRole(AppRole.superAdmin);
    s.approve(s.pending.first.id);
    s.reject(s.pending.first.id);
    expect(s.pending, isEmpty);
    expect(s.persons.where((p) => p.firstName == 'يوسف').length, 1);
    expect(s.persons.any((p) => p.firstName == 'زيد'), isFalse);
  });

  test('approve requires approver role', () async {
    final s = await fresh();
    s.setRole(AppRole.member);
    s.addPerson(draft);
    expect(s.approve(s.pending.first.id).ok, isFalse);
  });

  test('member edit proposal replaces record on approval', () async {
    final s = await fresh();
    s.setRole(AppRole.member);
    final edited = s.genealogy.byId(9)!.copyWith(currentPlace: 'مصراتة');
    s.updatePerson(edited);
    expect(s.genealogy.byId(9)!.currentPlace, 'طرابلس');
    s.setRole(AppRole.superAdmin);
    s.approve(s.pending.single.id);
    expect(s.genealogy.byId(9)!.currentPlace, 'مصراتة');
    expect(s.persons.length, 10);
  });

  test('supervisor refused outside branch', () async {
    final s = await fresh();
    s.setRole(AppRole.branchSupervisor);
    final r = s.addPerson(draft.copyWith(fatherId: 9));
    expect(r.ok, isFalse);
    expect(s.persons.length, 10);
  });

  test('merge selected duplicate moves selection to target', () async {
    final s = await fresh();
    s.select(10);
    expect(s.merge(10, 4).ok, isTrue);
    expect(s.selectedId, 4);
    expect(s.persons.length, 9);
  });

  test('merge needs admin', () async {
    final s = await fresh();
    s.setRole(AppRole.member);
    expect(s.merge(10, 4).ok, isFalse);
  });

  test('state survives reload', () async {
    final s = await fresh();
    s.addPerson(draft);
    s.setRole(AppRole.member);
    s.toggleHideSensitive();
    final s2 = await fresh();
    expect(s2.persons.length, 11);
    expect(s2.role, AppRole.member);
    expect(s2.hideSensitiveForMembers, isFalse);
  });

  test('corrupt storage falls back to seed', () async {
    SharedPreferences.setMockInitialValues({FamilyStore.storageKey: '{not json'});
    final s = await fresh();
    expect(s.persons.length, 10);
  });

  test('showSensitive follows role and privacy toggle', () async {
    final s = await fresh();
    expect(s.showSensitive, isTrue);
    s.setRole(AppRole.member);
    expect(s.showSensitive, isFalse);
    s.toggleHideSensitive();
    expect(s.showSensitive, isTrue);
  });
}
