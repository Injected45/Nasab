import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/media_store.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/outbox.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_family_repository.dart';

/// Everything beside adding and editing people, without a connection: deleting,
/// merging, the father above, requests, events, accounts, the privacy setting,
/// pictures and recordings, and what a device has to show.
void main() {
  late FakeFamilyRepository repo;
  late MemorySnapshotCache cache;
  late MemorySnapshotCache vault;
  late MemoryMediaStore media;

  setUp(() {
    repo = FakeFamilyRepository()..checkVersions = true;
    cache = MemorySnapshotCache();
    vault = MemorySnapshotCache();
    media = MemoryMediaStore();
  });

  Future<FamilyStore> open({String role = 'super_admin', int? branchRoot, int id = 1}) async {
    repo.role = role;
    final me = Me.fromJson({...meFor(role, branchRoot: branchRoot), 'id': id});
    final s = FamilyStore(repo: repo, cache: cache, vault: vault, media: media)..attachMe(me);
    await s.start(owner: me.cacheOwner, preferredSelectedId: 7);
    await s.mediaSettled();
    return s;
  }

  Future<FamilyStore> openThenLoseConnection({String role = 'super_admin', int? branchRoot}) async {
    final s = await open(role: role, branchRoot: branchRoot);
    repo.offline = true;
    await s.refresh();
    expect(s.offline, isTrue);
    return s;
  }

  Future<void> reconnect(FamilyStore s) async {
    repo.offline = false;
    await s.refresh();
    await s.mediaSettled();
  }

  void expectAllSent(FamilyStore s) =>
      expect([for (final o in s.unsent) '${o.kind.name}: ${o.error}'], isEmpty);

  /// What lies on the device outside the secure storage.
  Future<String> inTheOpen() async => jsonEncode([
    await cache.read(),
    await cache.named('pack').read(),
    await cache.named('outbox_1').read(),
  ]);

  List<Person> named(FamilyStore s, String name) => s.persons.where((p) => p.firstName == name).toList();
  List<Person> onServer(String name) => repo.persons.values.where((p) => p.firstName == name).toList();
  int writes(String kind) => repo.writes.where((w) => w.containsKey(kind)).length;

  ChangeRequestItem request(int id, Map<String, dynamic> payload, {int? personId}) => ChangeRequestItem(
    id: id,
    kind: personId == null ? RequestKind.add : RequestKind.edit,
    status: RequestStatus.pending,
    payload: payload,
    personId: personId,
    requesterName: 'عضو',
  );

  UserAccount account(int id, String name, {AppRole role = AppRole.member}) => UserAccount(
    id: id,
    name: name,
    phone: '+21891555010$id',
    role: role,
    roleLabel: role.label,
    scopeLabel: role == AppRole.superAdmin ? 'كامل الشجرة' : 'يرى الشجرة كاملة',
    isActive: true,
  );

  group('deleting', () {
    test('a branch goes at once, and on the server when the connection returns', () async {
      final s = await openThenLoseConnection();
      final branch = s.branchIds(4);
      expect(branch.length, greaterThan(2), reason: 'fixture sanity');
      s.select(7);
      final r = await s.deletePerson(4);
      expect((r.ok, r.message), (true, kSavedOnDevice));
      expect(s.persons.where((p) => branch.contains(p.id)), isEmpty);
      expect(s.selected, isNotNull);

      final again = await open();
      expect(again.genealogy.byId(4), isNull, reason: 'still gone after a restart');
      await reconnect(again);
      expectAllSent(again);
      expect(repo.persons.keys.where(branch.contains), isEmpty);
      expect(again.persons.where((p) => branch.contains(p.id)), isEmpty);
    });

    test('someone was added to the branch since: nothing is deleted before the user looks', () async {
      final s = await openThenLoseConnection();
      await s.deletePerson(7);
      repo.serverEdit(const Person(id: 90, firstName: 'يوسف', fatherId: 7));
      await reconnect(s);
      expect(s.refusedCount, 1);
      expect(s.unsent.single.error, contains('أُضيف إلى هذه الذرية'));
      expect(repo.persons[7], isNotNull);
      expect(named(s, 'يوسف'), hasLength(1));

      await s.retryUnsent(s.unsent.single.key);
      expectAllSent(s);
      expect(repo.persons[7], isNull);
      expect(onServer('يوسف'), isEmpty);
    });

    test('someone else deleted him first: nothing is left to settle', () async {
      final s = await openThenLoseConnection();
      await s.deletePerson(7);
      repo.serverDelete(7);
      await reconnect(s);
      expectAllSent(s);
      expect(s.genealogy.byId(7), isNull);
    });

    test('with a son added here and not sent, under his real id', () async {
      final s = await openThenLoseConnection();
      await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
      await s.deletePerson(7);
      expect(named(s, 'يوسف'), isEmpty);
      expect(s.unsentCount, 2);
      await reconnect(s);
      expectAllSent(s);
      expect(onServer('يوسف'), isEmpty);
      expect(repo.persons[7], isNull);
    });
  });

  test('a father above the first ancestor, and a brother under him', () async {
    final s = await openThenLoseConnection();
    final r = await s.addFatherOf(1, 'الجد');
    expect((r.ok, r.message), (true, kSavedOnDevice));
    final father = s.selected!;
    expect(father.firstName, 'الجد');
    expect(s.genealogy.byId(1)!.fatherId, father.id);
    await s.addPerson(Person(id: 0, firstName: 'يوسف', fatherId: father.id));

    await reconnect(s);
    expectAllSent(s);
    final saved = onServer('الجد').single;
    expect(repo.persons[1]!.fatherId, saved.id);
    expect(onServer('يوسف').single.fatherId, saved.id);
    expect(s.genealogy.byId(father.id)!.id, saved.id);
    expect((await s.addFatherOf(1, 'آخر')).message, 'لهذا الاسم أب مسجل بالفعل.');
  });

  group('merging', () {
    test('the children move at once', () async {
      final s = await openThenLoseConnection();
      final children = [for (final c in s.genealogy.childrenOf(5)) c.id];
      expect(children, isNotEmpty, reason: 'fixture sanity');
      final r = await s.mergePersons(5, 4);
      expect((r.ok, r.message), (true, kSavedOnDevice));
      expect(s.genealogy.byId(5), isNull);
      expect(s.genealogy.childrenOf(4).map((c) => c.id), containsAll(children));
      await reconnect(s);
      expectAllSent(s);
      expect(repo.persons[5], isNull);
      for (final c in children) {
        expect(repo.persons[c]!.fatherId, 4);
      }
    });

    test('into his own branch, or with a picture not sent yet, is refused at once', () async {
      final s = await openThenLoseConnection();
      expect((await s.mergePersons(4, 7)).message, 'لا يمكن الدمج في أحد أفراد ذرية السجل نفسه.');
      await s.uploadImage(5, [1], 'p.jpg', 'صفحة');
      expect((await s.mergePersons(5, 4)).ok, isFalse);
      expect(s.unsent, hasLength(1));
    });
  });

  group('requests', () {
    test('approving an addition shows the person, and what is added under him finds him', () async {
      repo.requests = [request(5, {'first_name': 'يوسف', 'father_id': 7, 'phone': '+218915550177'})];
      final s = await openThenLoseConnection();
      expect((s.requests.length, s.pendingCount), (1, 1));
      final r = await s.approve(s.requests.single);
      expect((r.ok, r.message), (true, kSavedOnDevice));
      expect((s.requests.length, s.pendingCount), (0, 0));
      final yusuf = named(s, 'يوسف').single;
      expect(s.deviceCard(yusuf.id)!.phone, '+218915550177');
      expect(await inTheOpen(), isNot(contains('+218915550177')), reason: 'the proposal holds a phone');
      await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: yusuf.id));

      await reconnect(s);
      expectAllSent(s);
      expect(onServer('يعقوب').single.fatherId, onServer('يوسف').single.id);
      expect((s.requests.length, s.pendingCount), (0, 0));
    });

    // Owner, 2026-12-23: a member proposes a wife, or her corrected name.
    test('approving a wife shows her at once, and what is added under her finds her', () async {
      repo.requests = [
        const ChangeRequestItem(
          id: 5,
          kind: RequestKind.wifeAdd,
          status: RequestStatus.pending,
          payload: {'wife_name': 'سعاد', 'origin_type': 'outside'},
          personId: 9,
          requesterName: 'عضو',
        ),
        const ChangeRequestItem(
          id: 6,
          kind: RequestKind.wifeEdit,
          status: RequestStatus.pending,
          payload: {'marriage_id': 103, 'wife_name': 'كريمة'},
          personId: 6,
          requesterName: 'عضو',
        ),
      ];
      final s = await openThenLoseConnection();
      expect((await s.approve(s.requests.first)).ok, isTrue);
      expect((await s.approve(s.requests.single)).ok, isTrue);
      expect(s.requests, isEmpty);
      final suad = s.genealogy.marriagesOf(9).singleWhere((m) => m.wifeName == 'سعاد');
      expect(s.genealogy.marriageById(103)!.wifeName, 'كريمة');
      await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: 9, marriageId: suad.id));

      await reconnect(s);
      expectAllSent(s);
      final onServerSuad = repo.marriages.values.singleWhere((m) => m.wifeName == 'سعاد');
      expect(onServerSuad.husbandId, 9);
      expect(onServer('يعقوب').single.marriageId, onServerSuad.id);
      expect(repo.marriages[103]!.wifeName, 'كريمة');
    });

    test('another approver made the wife already: what was added under her finds her', () async {
      repo.requests = [
        const ChangeRequestItem(
          id: 5,
          kind: RequestKind.wifeAdd,
          status: RequestStatus.pending,
          payload: {'wife_name': 'سعاد', 'origin_type': 'outside'},
          personId: 9,
          requesterName: 'عضو',
        ),
      ];
      final s = await openThenLoseConnection();
      await s.approve(s.requests.single);
      final suad = s.genealogy.marriagesOf(9).singleWhere((m) => m.wifeName == 'سعاد');
      await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: 9, marriageId: suad.id));
      repo.serverDecide(5, approve: true);

      await reconnect(s);
      expectAllSent(s);
      final made = repo.marriages.values.where((m) => m.wifeName == 'سعاد').single;
      expect(onServer('يعقوب').single.marriageId, made.id);
    });

    test('approving an edit, and refusing another', () async {
      repo.requests = [
        request(5, {'nickname': 'الشيخ'}, personId: 7),
        request(6, {'nickname': 'خطأ'}, personId: 9),
      ];
      final s = await openThenLoseConnection();
      await s.approve(s.requests.first);
      await s.reject(s.requests.single, note: 'غير صحيح');
      expect(s.requests, isEmpty);
      expect(s.genealogy.byId(7)!.nickname, 'الشيخ');
      await reconnect(s);
      expectAllSent(s);
      expect(repo.persons[7]!.nickname, 'الشيخ');
      expect(repo.persons[9]!.nickname, isNot('خطأ'));
      expect(repo.writes.last, {'reject': 6, 'note': 'غير صحيح'});
    });

    test('another approver decided the same: done. The opposite: the user is told', () async {
      repo.requests = [
        request(5, {'first_name': 'يوسف', 'father_id': 7}),
        request(6, {'first_name': 'هارون', 'father_id': 7}),
      ];
      final s = await openThenLoseConnection();
      await s.approve(s.requests.first);
      await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: named(s, 'يوسف').single.id));
      await s.approve(s.requests.single);
      repo.serverDecide(5, approve: true);
      repo.serverDecide(6, approve: false);

      await reconnect(s);
      expect(s.refusedCount, 1);
      expect(s.unsent.single.request, 6);
      expect(named(s, 'هارون'), isEmpty);
      expect(onServer('يوسف'), hasLength(1));
      expect(onServer('يعقوب').single.fatherId, onServer('يوسف').single.id);
    });

    test('a member sees his own requests and cannot decide', () async {
      repo.requests = [request(5, {'first_name': 'يوسف', 'father_id': 7})];
      final s = await openThenLoseConnection(role: 'member');
      expect(s.requests, hasLength(1));
      expect((await s.approve(s.requests.single)).ok, isFalse);
      expect((await s.deletePerson(9)).ok, isFalse);
      expect((await s.setHideSensitive(false)).ok, isFalse);
      expect((await s.postEvent(type: EventType.gathering, title: 'لقاء')).ok, isFalse);
      expect(s.unsent, isEmpty);
    });
  });

  test('an event is posted and another deleted; one not sent yet is simply dropped', () async {
    final s = await openThenLoseConnection();
    final old = s.events.single.id;
    await s.postEvent(type: EventType.newBirth, title: 'مولود', date: DateTime(2026, 12, 1));
    await s.postEvent(type: EventType.gathering, title: 'خطأ');
    await s.removeEvent(s.events.first.id);
    expect(s.unsentCount, 1);
    await s.removeEvent(old);
    expect(s.events.single.title, 'مولود');
    expect(s.events.single.canDelete, isTrue);

    await reconnect(s);
    expectAllSent(s);
    expect(repo.eventList.single.title, 'مولود');
    expect(repo.eventList.single.date, '2026/12/1');
    expect(s.events.single.id, repo.eventList.single.id);
  });

  group('accounts', () {
    test('created and changed as the server will; the phones lie only in the secure storage', () async {
      repo.accounts = [account(1, 'مدير', role: AppRole.superAdmin), account(2, 'عضو')];
      final s = await openThenLoseConnection();
      expect(s.users, hasLength(2));
      await s.saveAccount(null, {
        'name': 'جديد',
        'phone': '٠٩١٥٥٥٠١٩٩',
        'role': 'member',
        'linked_person_id': 7,
        'view_scope': 'line',
        'view_root_person_id': 4,
      });
      final member = s.users.firstWhere((u) => u.id == 2);
      await s.saveAccount(member, {
        'name': 'عضو',
        'phone': member.phone,
        'role': 'branch_supervisor',
        'linked_person_id': 4,
        'view_scope': 'all',
        'view_root_person_id': null,
      });
      final made = s.users.firstWhere((u) => u.name == 'جديد');
      expect(made.phone, '+218915550199', reason: 'one form for every number');
      expect((made.scopeLabel, made.branchRootPersonId), ('يرى نسبه حتى سالم وذريته', 7));
      final changed = s.users.firstWhere((u) => u.id == 2);
      expect((changed.scopeLabel, changed.branchRootPersonId), ('يرى الشجرة كاملة', 4));
      final open1 = await inTheOpen();
      expect(open1, isNot(contains('+218915550199')));
      expect(open1, isNot(contains(member.phone)));

      final again = await open();
      expect(again.users, hasLength(3));
      await reconnect(again);
      expectAllSent(again);
      expect(repo.writes.firstWhere((w) => w['user'] == 3)['fields'], containsPair('phone', '+218915550199'));
      expect(repo.writes.firstWhere((w) => w['user'] == 2)['fields'], {
        'role': 'branch_supervisor',
        'linked_person_id': 4,
      }, reason: 'only what changed');
      final sent = repo.accounts.firstWhere((u) => u.id == 3);
      expect((sent.viewScope, sent.viewRootPersonId, sent.branchRootPersonId), ('line', 4, 7));
      expect(again.users.firstWhere((u) => u.id == 3).scopeLabel, made.scopeLabel, reason: 'the device said what the server says');
      expect(await vault.named('secrets_1').read(), isNull, reason: 'nothing private is kept once it is sent');
    });

    test('what the server would refuse is refused in place', () async {
      repo.accounts = [account(1, 'مدير', role: AppRole.superAdmin), account(2, 'عضو')];
      final s = await openThenLoseConnection();
      Future<Map<String, List<String>>> errorsOf(UserAccount? u, Map<String, dynamic> f) async {
        try {
          await s.saveAccount(u, f);
        } on ApiException catch (e) {
          return e.fieldErrors;
        }
        return const {};
      }

      final good = {'name': 'جديد', 'phone': '0915550199', 'role': 'member', 'linked_person_id': 7};
      expect((await errorsOf(null, {...good, 'phone': '0915550102'})).keys, ['phone']);
      expect((await errorsOf(null, {...good, 'phone': '12'})).keys, ['phone']);
      expect(await errorsOf(null, {...good, 'linked_person_id': null}), {
        'linked_person_id': ['اختر اسم المشترك من الشجرة.'],
      });
      expect(await errorsOf(null, {...good, 'view_scope': 'line'}), {
        'view_root_person_id': ['اختر الجد الذي يرى نسبه حتى يبلغه.'],
      });
      expect(await errorsOf(null, {...good, 'view_scope': 'line', 'view_root_person_id': 5}), {
        'view_root_person_id': ['هذا الاسم ليس من أجداده.'],
      }, reason: 'مختار is his great-uncle, not his ancestor');
      expect((await errorsOf(s.users.firstWhere((u) => u.id == 1), {'is_active': false})).keys, ['role']);
      expect(s.unsent, isEmpty);
      expect(await errorsOf(null, {...good, 'role': 'super_admin', 'linked_person_id': null}), isEmpty,
          reason: 'a super admin needs no name of the tree');
    });
  });

  test('the privacy switch: only the last choice is sent', () async {
    final s = await openThenLoseConnection();
    expect(s.hideSensitiveForMembers, isTrue);
    await s.setHideSensitive(false);
    await s.setHideSensitive(true);
    await s.setHideSensitive(false);
    expect(s.unsentCount, 1);
    expect(s.hideSensitiveForMembers, isFalse);
    await reconnect(s);
    expectAllSent(s);
    expect(repo.hideSensitive, isFalse);
    expect(s.hideSensitiveForMembers, isFalse);
    expect(s.hasLists, isTrue, reason: 'read again after the reload it causes');
  });

  test('a subscriber proposes in his own branch only, also without a connection', () async {
    final s = await openThenLoseConnection(role: 'member', branchRoot: 6);
    final out = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 9));
    expect((out.ok, out.message), (false, 'خارج نطاق الفرع المخصص لك (فرع عبدالله فقط).'));
    expect(s.unsent, isEmpty, reason: 'refused in place, nothing kept to send');
    final mine = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    expect(mine.ok, isTrue);
    expect(s.unsent.single.review, isTrue, reason: 'it waits for the super admin');
  });

  test('a subscriber who only views adds nothing, also without a connection', () async {
    final viewer = await openThenLoseConnection(role: 'viewer');
    final none = await viewer.addPerson(const Person(id: 0, firstName: 'يونس', fatherId: 7));
    expect((none.ok, none.message), (false, 'صلاحيتك عرض فقط.'));
    expect(viewer.unsent, isEmpty);
  });

  test('a password change left in an old outbox is let go: sign-in is by a code now', () async {
    await cache.named('outbox_1').write({
      'ops': [
        {
          'key': 'from-build-47',
          'kind': OpKind.changePassword.name,
          'id': 0,
          'fields': <String, dynamic>{},
          'sealed': {'fields': ['current_password', 'password']},
          'created_at': '2026-12-20T10:00:00.000Z',
        },
      ],
    });
    await vault.named('secrets_1').write({
      'from-build-47': {
        'fields': {'current_password': 'password', 'password': 'new-password'},
      },
    });
    final s = await open();
    await reconnect(s);
    expectAllSent(s);
    expect(s.unsentCount + s.refusedCount, 0);
    expect(repo.writes, isEmpty, reason: 'nothing is asked of the server');
    expect(await vault.named('secrets_1').read(), isNull, reason: 'the old password is not kept');
  });

  group('pictures and recordings', () {
    test('a picture shows at once, survives a restart, and is sent once', () async {
      final s = await openThenLoseConnection();
      final r = await s.uploadImage(7, [1, 2, 3], 'page.JPG', 'صفحة ٣');
      expect((r.ok, r.message), (true, kSavedOnDevice));
      expect(s.isUnsent(7), isTrue);

      final again = await open();
      final shown = again.deviceCard(7)!.images.single;
      expect(shown.title, 'صفحة ٣');
      expect(shown.path, endsWith('.jpg'));
      await reconnect(again);
      expectAllSent(again);
      final saved = repo.persons[7]!.images.single;
      expect(repo.uploaded['img_${saved.id}'], [1, 2, 3]);
      expect(media.named('unsent_1').files, isEmpty, reason: 'the copy that waited is gone');
      expect(media.files['img_${saved.id}'], [1, 2, 3], reason: 'kept for offline without downloading it back');
      expect(again.deviceCard(7)!.images.single.path, isNotNull);
      expect(writes('image'), 1);
    });

    test('a picture of someone added offline follows him', () async {
      final s = await openThenLoseConnection();
      await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
      await s.uploadImage(s.selectedId, [1], 'p.jpg', 'صفحة');
      await reconnect(s);
      expectAllSent(s);
      expect(onServer('يوسف').single.images.single.title, 'صفحة');
    });

    test('one not sent is dropped with its file; one on the server is deleted there', () async {
      repo.serverEdit(repo.persons[9]!.copyWith(images: const [SourceImage(id: 3, title: 'قديمة')]));
      final s = await openThenLoseConnection();
      expect(s.deviceCard(9)!.images.single.path, isNotNull, reason: 'downloaded while there was a connection');
      await s.uploadImage(9, [1], 'p.jpg', 'خطأ');
      await s.deleteImage(9, s.deviceCard(9)!.images.last.id);
      expect(s.unsent, isEmpty);
      expect(media.named('unsent_1').files, isEmpty);
      await s.deleteImage(9, 3);
      expect(s.deviceCard(9)!.images, isEmpty);
      await reconnect(s);
      expectAllSent(s);
      expect(repo.persons[9]!.images, isEmpty);
      expect(media.files.keys.where((k) => k == 'img_3'), isEmpty, reason: 'its copy goes too');
    });

    test('a recording: the last one chosen is the one sent', () async {
      final s = await openThenLoseConnection();
      await s.uploadNarration(7, [1], 'a.m4a', 'الأولى');
      await s.uploadNarration(7, [2], 'b.m4a', 'الثانية');
      expect(s.unsentCount, 1);
      expect(media.named('unsent_1').files, hasLength(1));
      final card = s.deviceCard(7)!;
      expect(card.audioTitle, 'الثانية');
      expect(card.narrationPath, endsWith('.m4a'));
      expect(s.genealogy.byId(7)!.hasNarration, isTrue);
      await reconnect(s);
      expectAllSent(s);
      expect(repo.uploaded['nar_7'], [2]);
      expect(writes('narration'), 1);
      expect(s.deviceCard(7)!.narrationPath, isNotNull);
    });

    test('deleting a recording, on the server or only here', () async {
      repo.serverEdit(repo.persons[9]!.copyWith(audioTitle: null));
      final s = await openThenLoseConnection();
      await s.uploadNarration(9, [1], 'a.m4a', 'خطأ');
      expect((await s.deleteNarration(9)).message, 'تم حذف المروية.');
      expect(s.unsent, isEmpty);
      expect(s.deviceCard(9)!.audioTitle, isNull);

      expect(s.deviceCard(4)!.audioTitle, isNotNull, reason: 'fixture sanity');
      await s.deleteNarration(4);
      expect(s.deviceCard(4)!.audioTitle, isNull);
      await reconnect(s);
      expectAllSent(s);
      expect(repo.persons[4]!.audioTitle, isNull);
    });

    test('a refused picture waits for the user and holds up neither the names nor the next one', () async {
      final s = await openThenLoseConnection();
      await s.uploadImage(7, [1], 'a.jpg', 'الأولى');
      await s.uploadImage(7, [2], 'b.jpg', 'الثانية');
      await s.setBio(9, 'نبذة');
      media.named('unsent_1').files.remove(s.unsent.first.fields['file']);
      await reconnect(s);
      expect(s.unsent.single.error, 'الملف لم يعد على هذا الجهاز.');
      expect(repo.persons[9]!.bio, 'نبذة');
      expect(repo.persons[7]!.images.single.title, 'الثانية');
    });

    test('the copies are on the device after a sync, and go with the account', () async {
      repo.serverEdit(repo.persons[9]!.copyWith(images: const [SourceImage(id: 3, title: 'صفحة')]));
      final s = await open();
      expect(media.files.keys, contains('img_3'));
      expect(media.files.keys.where((k) => k.startsWith('nar_4_')), hasLength(1));
      final calls = repo.fileCalls;
      await s.refresh();
      await s.mediaSettled();
      expect(repo.fileCalls, calls, reason: 'fetched once');

      repo.offline = true;
      await s.refresh();
      await s.uploadImage(7, [1], 'a.jpg', 'لم تُرسل');
      await s.clear();
      expect(media.files, isEmpty);
      expect(media.named('unsent_1').files, hasLength(1), reason: 'unsent work outlives a sign-out');
    });

    test('where there are no files (the web) an upload says it needs the connection', () async {
      final s = FamilyStore(repo: repo, cache: cache, vault: vault)..attachMe(Me.fromJson(meFor('super_admin')));
      await s.start(owner: '1');
      repo.offline = true;
      await s.refresh();
      final r = await s.uploadImage(7, [1], 'a.jpg', 'صفحة');
      expect((r.ok, r.message), (false, ApiException.connection));
      expect(s.unsent, isEmpty);
    });
  });

  group('what the device shows', () {
    test('the whole card: phone, national id, pictures and recording', () async {
      repo.serverEdit(repo.persons[7]!.copyWith(nationalId: '119900112233'));
      await open();
      repo.offline = true;
      final s = await open();
      final card = s.deviceCard(7)!;
      expect(card.phone, repo.persons[7]!.phone);
      expect(card.nationalId, '119900112233');
      expect(card.isMasked('phone'), isFalse);
      expect(card.audioTitle, repo.persons[7]!.audioTitle);
      expect(s.cardIncomplete, isFalse);
      final text = await inTheOpen();
      expect(text, isNot(contains('119900112233')));
      expect(text, isNot(contains(repo.persons[7]!.phone!)));
    });

    test('someone with no phone on record shows none, and one can be added', () async {
      repo.serverEdit(Person.fromApi({...repo.persons[9]!.toApiFields(), 'id': 9, 'phone': null}));
      final s = await openThenLoseConnection();
      final card = s.deviceCard(9)!;
      expect((card.phone, card.isMasked('phone')), (null, false));
      await s.updatePerson(card, card.copyWith(phone: '+218915550188'));
      expect(s.deviceCard(9)!.phone, '+218915550188');
      await reconnect(s);
      expect(repo.persons[9]!.phone, '+218915550188');
    });

    test('a member never gets what the server hides from him', () async {
      repo.maskedOnCard = ['phone', 'national_id'];
      final s = await openThenLoseConnection(role: 'member');
      final card = s.deviceCard(7)!;
      expect((card.phone, card.isMasked('phone')), (null, true));
      expect(s.cardIncomplete, isFalse, reason: 'nothing is missing that he may see');
      expect(s.users, isEmpty);
    });

    test('the requests, the accounts, their activity and the history', () async {
      repo
        ..requests = [request(5, {'first_name': 'يوسف', 'father_id': 7})]
        ..accounts = [account(2, 'عضو')]
        ..activity = {2: const UserActivity(added: 4, items: [ActivityItem(action: 'person.updated', personId: 7)])}
        ..historyRows = {
          7: [
            {'action': 'person.updated', 'user': {'id': 1, 'name': 'مدير'}, 'fields': ['nickname'], 'created_at': null},
          ],
        };
      await open();
      repo.offline = true;
      final s = await open();
      expect(s.hasLists, isTrue);
      expect(s.requests.single.payload['first_name'], 'يوسف');
      expect(s.users.single.name, 'عضو');
      expect(s.activityOf(2).added, 4);
      expect(s.historyOf(7).single.changedLabels, ['الكنية']);
      expect(s.historyOf(9), isEmpty);
    });

    test('only the sections that changed come over the line', () async {
      final s = await open();
      expect(repo.packSent, containsAll(['media', 'private', 'requests', 'users']));
      await s.refreshLists();
      expect(repo.packSent, isEmpty);
      expect(s.deviceCard(7)!.phone, isNotNull);
      repo.requests = [request(5, {'first_name': 'يوسف', 'father_id': 7})];
      await s.refresh();
      expect(repo.packSent, ['requests']);
      expect(s.requests, hasLength(1));
      final calls = repo.packCalls;
      await s.refresh();
      expect(repo.packCalls, calls, reason: 'nothing changed');
    });

    test('when the privacy setting changes, nothing read before it stays', () async {
      final s = await open(role: 'member');
      expect(s.deviceCard(7)!.phone, isNotNull);
      repo.maskedOnCard = ['phone', 'national_id'];
      await repo.setHideSensitiveForMembers(false);
      await repo.setHideSensitiveForMembers(true);
      await s.refresh();
      expect(s.deviceCard(7)!.phone, isNull);
      expect(jsonEncode((await vault.named('pack').read())!['sections']), isNot(contains('"private"')));
    });

    test('signing out, or in as someone else, leaves nothing of it behind', () async {
      final s = await open();
      expect(await vault.named('pack').read(), isNotNull);
      await s.clear();
      expect(await vault.named('pack').read(), isNull);
      expect(await cache.named('pack').read(), isNull);
      expect(s.hasLists, isFalse);

      // The app was killed while signed in, and another account opens it.
      await open();
      repo.offline = true;
      final other = await open(id: 2);
      expect(other.persons, isEmpty);
      expect(await vault.named('pack').read(), isNull);
      expect(media.files, isEmpty);
    });
  });

  group('the private fields of an unsent write', () {
    test('are kept apart, and come back after a restart', () async {
      final s = await openThenLoseConnection();
      final card = s.deviceCard(9)!;
      await s.updatePerson(card, card.copyWith(phone: '+218915550188', nickname: 'الشيخ'));
      final text = await inTheOpen();
      expect(text, contains('الشيخ'));
      expect(text, isNot(contains('+218915550188')));
      final again = await open();
      expect(again.deviceCard(9)!.phone, '+218915550188');
      await reconnect(again);
      expect(repo.persons[9]!.phone, '+218915550188');
      expect(repo.persons[9]!.nickname, 'الشيخ');
    });

    test('when the secure storage lost them, the write is not sent without them', () async {
      final s = await openThenLoseConnection();
      final card = s.deviceCard(9)!;
      await s.updatePerson(card, card.copyWith(phone: '+218915550188', nickname: 'الشيخ'));
      await vault.named('secrets_1').clear();
      final again = await open();
      expect(again.unsent.single.error, PendingOp.lostSecret);
      expect(FamilyStore.canRetry(again.unsent.single), isFalse);
      await reconnect(again);
      expect(repo.persons[9]!.nickname, isNot('الشيخ'));
    });

    test('a phone that Build 38 left in the plain file is sent, and leaves it', () async {
      final online = await open();
      await cache.named('outbox_1').write({
        'next_local': kLocalIdBase + 1,
        'ops': [
          {
            'key': PendingOp.newKey(),
            'kind': 'createPerson',
            'id': kLocalIdBase,
            'fields': {'first_name': 'يوسف', 'father_id': 7, 'phone': '+218915550177'},
            'before': <String, dynamic>{},
            'version': 1,
            'review': false,
            'attempted': false,
            'error': null,
            'current': null,
            'created_at': '2026-12-19T08:00:00.000Z',
          },
        ],
      });
      expect(online.unsent, isEmpty);
      repo.offline = true;
      final s = await open();
      expect(s.deviceCard(named(s, 'يوسف').single.id)!.phone, '+218915550177');
      expect(await inTheOpen(), isNot(contains('+218915550177')), reason: 'moved as soon as the app opens');
      final again = await open();
      expect(again.deviceCard(named(again, 'يوسف').single.id)!.phone, '+218915550177');
      await reconnect(again);
      expectAllSent(again);
      expect(onServer('يوسف').single.phone, '+218915550177');
    });
  });

  // The answer is lost after the server applied the write: sent again with the
  // same key, it must change nothing more, whatever the write is.
  final kinds = <String, (String, Future<Object> Function(FamilyStore))>{
    'a deletion': ('delete', (s) => s.deletePerson(7)),
    'a father above': ('father', (s) => s.addFatherOf(1, 'الجد')),
    'a merge': ('merge', (s) => s.mergePersons(5, 4)),
    'an approval': ('approve', (s) => s.approve(s.requests.single)),
    'a refusal': ('reject', (s) => s.reject(s.requests.single)),
    'an event': ('event', (s) => s.postEvent(type: EventType.gathering, title: 'لقاء')),
    'an event deleted': ('event_deleted', (s) => s.removeEvent(1)),
    'an account': (
      'user',
      (s) => s.saveAccount(null, {'name': 'ج', 'phone': '+218915550199', 'role': 'member', 'linked_person_id': 7}),
    ),
    'the privacy switch': ('hide', (s) => s.setHideSensitive(false)),
    'a picture': ('image', (s) => s.uploadImage(7, [1], 'a.jpg', 'صفحة')),
    'a picture deleted': ('image_deleted', (s) => s.deleteImage(9, 3)),
    'a recording': ('narration', (s) => s.uploadNarration(7, [1], 'a.m4a', 'مروية')),
    'a recording deleted': ('narration_deleted', (s) => s.deleteNarration(4)),
  };
  for (final MapEntry(key: name, value: (kind, act)) in kinds.entries) {
    test('$name whose answer was lost is applied once', () async {
      repo
        ..requests = [request(5, {'first_name': 'يوسف', 'father_id': 7})]
        ..serverEdit(repo.persons[9]!.copyWith(images: const [SourceImage(id: 3, title: 'صفحة')]));
      final s = await open();
      repo.loseNextAnswer = true;
      await act(s);
      expect(s.offline, isTrue);
      expect(s.unsentCount, 1);
      expect(writes(kind), 1, reason: 'it did arrive');

      final again = await open();
      expect(again.unsentCount, 1);
      await reconnect(again);
      expectAllSent(again);
      expect(writes(kind), 1);
    });
  }
}
