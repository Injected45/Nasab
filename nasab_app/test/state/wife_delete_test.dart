import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/outbox.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_family_repository.dart';

/// Deleting a wife (owner, 2026-12-26: «اجعل الحذف للزوجة الغير مرتبطة بابناء
/// فقط اما اذا ارتبط بها ابناء فلا يتم الحذف»): the super admin's, only with no
/// children, online and offline, by MarriageWriter::delete's rules.
void main() {
  late FakeFamilyRepository repo;
  late MemorySnapshotCache cache;

  /// خالد (9) has no wife in the demo family: one added by mistake.
  const wrong = Marriage(id: 201, husbandId: 9, wifeName: 'زوجة بالخطأ', originType: Marriage.outsideLabel);

  setUp(() {
    repo = FakeFamilyRepository()..checkVersions = true;
    repo.serverEditMarriage(wrong);
    cache = MemorySnapshotCache();
  });

  Future<FamilyStore> open({String role = 'super_admin'}) async {
    repo.role = role;
    final me = Me.fromJson({...meFor(role), 'id': 1});
    final s = FamilyStore(repo: repo, cache: cache)..attachMe(me);
    await s.start(owner: me.cacheOwner, preferredSelectedId: 7);
    return s;
  }

  Future<FamilyStore> offline({String role = 'super_admin'}) async {
    final s = await open(role: role);
    repo.offline = true;
    await s.refresh();
    expect(s.offline, isTrue);
    return s;
  }

  Future<void> reconnect(FamilyStore s) async {
    repo.offline = false;
    await s.refresh();
  }

  test('a wife with no children goes, here and on the server', () async {
    final other = FamilyStore(repo: repo, cache: MemorySnapshotCache())..attachMe(Me.fromJson({...meFor('super_admin'), 'id': 2}));
    await other.start(owner: other.me!.cacheOwner, preferredSelectedId: 7);
    expect(other.genealogy.marriageById(201), isNotNull);

    final s = await open();
    final r = await s.deleteWife(s.genealogy.marriageById(201)!);
    expect((r.ok, r.message), (true, 'تم حذف الزوجة.'));
    expect(s.genealogy.marriageById(201), isNull);
    expect(repo.marriages.containsKey(201), isFalse);
    expect(repo.writes.last, {'delete_marriage': 201, 'with_record': false});

    // Another device learns it from the delta.
    await other.refresh();
    expect(other.genealogy.marriageById(201), isNull);
  });

  test('a wife with children stays, and nothing is sent', () async {
    final s = await open();
    final mother = s.genealogy.marriageById(104)!; // خالد's mother
    final r = await s.deleteWife(mother);
    expect((r.ok, r.message), (false, kWifeHasChildren));
    expect(s.genealogy.marriageById(104), isNotNull);
    expect(repo.marriages.containsKey(104), isTrue);
    expect(repo.writes.where((w) => w.containsKey('delete_marriage')), isEmpty);
  });

  test('only the super admin deletes a wife, with or without a connection', () async {
    final s = await open(role: 'branch_supervisor');
    expect((await s.deleteWife(s.genealogy.marriageById(201)!)).message, kWifeDeleteAdminOnly);
    repo.offline = true;
    await s.refresh();
    expect((await s.deleteWife(s.genealogy.marriageById(201)!)).message, kWifeDeleteAdminOnly);
    expect(s.unsent, isEmpty);
    expect(repo.marriages.containsKey(201), isTrue);
  });

  test('offline: gone at once, kept after a restart, sent once with her lonely record', () async {
    repo.serverEdit(const Person(id: 50, firstName: 'هند', gender: Gender.female, stage: 5));
    repo.serverEditMarriage(
      const Marriage(id: 202, husbandId: 9, wifeName: 'هند', wifeId: 50, originType: Marriage.outsideLabel, order: 2),
    );
    final s = await offline();
    final m = s.genealogy.marriageById(202)!;
    expect(s.wifeRecordGoes(m), isTrue);
    final r = await s.deleteWife(m);
    expect((r.ok, r.message), (true, kSavedOnDevice));
    expect(s.genealogy.marriageById(202), isNull);
    expect(s.genealogy.byId(50), isNull, reason: 'her record alone would stand as the first name of a line');
    expect(s.unsent.single.kind, OpKind.deleteMarriage);

    final again = await open();
    expect(again.offline, isTrue);
    expect(again.genealogy.marriageById(202), isNull);

    await reconnect(again);
    expect((again.unsentCount, again.refusedCount), (0, 0));
    expect(repo.marriages.containsKey(202), isFalse);
    expect(repo.persons.containsKey(50), isFalse);
    expect(repo.writes.where((w) => w.containsKey('delete_marriage')), [
      {'delete_marriage': 202, 'with_record': true},
    ]);
    expect(again.genealogy.byId(50), isNull);
  });

  test('a daughter of the family who was his wife keeps her record', () async {
    repo.serverEdit(const Person(id: 51, firstName: 'مريم', gender: Gender.female, fatherId: 5, stage: 5));
    repo.serverEditMarriage(
      const Marriage(id: 203, husbandId: 9, wifeName: 'مريم بنت مختار', wifeId: 51, originType: Marriage.insideLabel, order: 2),
    );
    final s = await offline();
    final m = s.genealogy.marriageById(203)!;
    expect(s.wifeRecordGoes(m), isFalse);
    await s.deleteWife(m);
    expect(s.genealogy.marriageById(203), isNull);
    expect(s.genealogy.byId(51), isNotNull);

    await reconnect(s);
    expect(repo.persons.containsKey(51), isTrue);
    expect(s.genealogy.byId(51), isNotNull);
  });

  test('a child added offline under her holds the deletion back', () async {
    final s = await offline();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 9, marriageId: 201));
    final r = await s.deleteWife(s.genealogy.marriageById(201)!);
    expect((r.ok, r.message), (false, kWifeHasChildren));
    expect(s.genealogy.marriageById(201), isNotNull);
  });

  test('a wife added here and never sent is simply dropped, with her own record', () async {
    final s = await offline();
    final m = await s.addMarriage(husbandId: 9, wifeName: 'سعاد', originType: Marriage.outsideLabel);
    await s.createWifeRecord(s.genealogy.marriageById(m.id)!, alive: true);
    final linked = s.genealogy.marriageById(m.id)!;
    expect(isLocalId(linked.wifeId), isTrue);

    final r = await s.deleteWife(linked);
    expect((r.ok, r.message), (true, 'تم حذف الزوجة.'));
    expect(s.unsent, isEmpty);
    expect(s.persons.where((p) => p.firstName == 'سعاد'), isEmpty);

    await reconnect(s);
    expect(repo.marriages.values.where((x) => x.wifeName == 'سعاد'), isEmpty);
    expect(repo.persons.values.where((p) => p.firstName == 'سعاد'), isEmpty);
  });

  test('what was proposed about her leaves the list of requests', () async {
    repo.requests = [
      const ChangeRequestItem(
        id: 7,
        kind: RequestKind.wifeEdit,
        status: RequestStatus.pending,
        payload: {'marriage_id': 201, 'wife_name': 'اسم آخر'},
        requesterName: 'عضو',
      ),
    ];
    final s = await offline();
    expect(s.requests, hasLength(1));
    await s.deleteWife(s.genealogy.marriageById(201)!);
    expect(s.requests, isEmpty);

    await reconnect(s);
    expect(s.requests, isEmpty);
    expect(repo.decided[7]?.$1, RequestStatus.rejected);
  });

  test('a child added under her elsewhere meanwhile: refused with the reason, and she is back', () async {
    repo.serverEdit(const Person(id: 50, firstName: 'هند', gender: Gender.female, stage: 5));
    repo.serverEditMarriage(
      const Marriage(id: 202, husbandId: 9, wifeName: 'هند', wifeId: 50, originType: Marriage.outsideLabel, order: 2),
    );
    final s = await offline();
    await s.deleteWife(s.genealogy.marriageById(202)!);
    expect(s.genealogy.marriageById(202), isNull);
    repo.serverEdit(const Person(id: 60, firstName: 'يوسف', fatherId: 9, marriageId: 202, stage: 5));

    await reconnect(s);
    expect(s.refusedCount, 1);
    expect(s.unsent.single.error, kWifeHasChildren);
    expect(s.genealogy.marriageById(202), isNotNull);
    expect(s.genealogy.byId(50), isNotNull);
    expect(repo.marriages.containsKey(202), isTrue);
  });

  test('deleted on another device meanwhile: done, nothing left to send', () async {
    final s = await offline();
    await s.deleteWife(s.genealogy.marriageById(201)!);
    repo.serverDeleteMarriage(201);

    await reconnect(s);
    expect((s.unsentCount, s.refusedCount), (0, 0));
    expect(s.genealogy.marriageById(201), isNull);
  });
}
