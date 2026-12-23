import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/outbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_family_repository.dart';

/// Adding and editing without a connection: kept on the device, shown at once,
/// sent once, in order, when the connection returns.
void main() {
  late FakeFamilyRepository repo;
  late MemorySnapshotCache cache;

  setUp(() {
    repo = FakeFamilyRepository()..checkVersions = true;
    cache = MemorySnapshotCache();
  });

  /// The app opened by [role], as the session does it.
  Future<FamilyStore> open({String role = 'super_admin', int? branchRoot, int id = 1}) async {
    final me = Me.fromJson({...meFor(role, branchRoot: branchRoot), 'id': id});
    final s = FamilyStore(repo: repo, cache: cache)..attachMe(me);
    await s.start(owner: me.cacheOwner, preferredSelectedId: 7);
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
  }

  List<Person> named(FamilyStore s, String name) => s.persons.where((p) => p.firstName == name).toList();
  List<Person> onServer(String name) => repo.persons.values.where((p) => p.firstName == name).toList();

  test('the home page is there on a cold start without a connection', () async {
    final online = await open();
    expect(online.events, isNotEmpty);
    repo.offline = true;

    final s = await open();
    expect(s.offline, isTrue);
    expect(s.events.single.title, online.events.single.title);
    expect(s.events.single.canDelete, isTrue);
    expect(s.locations, online.locations);
  });

  test('a son added offline shows at once, survives a restart, and is sent once', () async {
    final s = await openThenLoseConnection();
    final r = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7, stage: 5));

    expect(r.ok, isTrue);
    expect(r.message, kSavedOnDevice);
    final local = s.selected!;
    expect(local.firstName, 'يوسف');
    expect(isLocalId(local.id), isTrue);
    expect(s.genealogy.childrenOf(7).last.id, local.id, reason: 'last among his brothers, as entered');
    expect(s.unsentCount, 1);
    expect(s.isUnsent(local.id), isTrue);
    expect(onServer('يوسف'), isEmpty);

    final again = await open();
    expect(again.offline, isTrue);
    expect(named(again, 'يوسف'), hasLength(1));

    await reconnect(again);
    final sent = named(again, 'يوسف').single;
    expect(isLocalId(sent.id), isFalse);
    expect(again.genealogy.byId(local.id)?.id, sent.id, reason: 'a screen opened on the local id still finds him');
    expect(again.unsentCount, 0);
    await again.refresh();
    expect(onServer('يوسف'), hasLength(1));
  });

  test('the selected person stays selected when he gets his real id', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    await reconnect(s);
    expect(s.selected!.firstName, 'يوسف');
    expect(isLocalId(s.selectedId), isFalse);
  });

  test('a wife, her son and his son go up in order, each under the right record', () async {
    final s = await openThenLoseConnection();
    final wife = await s.addMarriage(husbandId: 9, wifeName: 'سعاد', originType: Marriage.outsideLabel);
    await s.addPerson(Person(id: 0, firstName: 'يوسف', fatherId: 9, marriageId: wife.id));
    final son = s.selected!;
    await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: son.id));
    await s.updatePerson(s.genealogy.byId(son.id)!, s.genealogy.byId(son.id)!.copyWith(nickname: 'الصديق'));
    expect(s.unsentCount, 4);
    expect(s.genealogy.childrenByBatn(9).any((b) => b.title.startsWith('سعاد')), isTrue);
    expect(s.genealogy.nasabOf(s.selectedId), startsWith('يعقوب يوسف'));

    await reconnect(s);
    expect(s.unsentCount, 0);
    expect(s.refusedCount, 0);
    final marriage = repo.marriages.values.singleWhere((m) => m.wifeName == 'سعاد');
    final yusuf = onServer('يوسف').single, yaqub = onServer('يعقوب').single;
    expect(yusuf.marriageId, marriage.id);
    expect(yusuf.nickname, 'الصديق');
    expect(yaqub.fatherId, yusuf.id);
    expect(s.genealogy.marriageById(yusuf.marriageId)!.wifeName, 'سعاد');
  });

  test('what is written offline about a wife from outside goes up with her, and moves into her record', () async {
    final s = await openThenLoseConnection();
    final wife = await s.addMarriage(husbandId: 9, wifeName: 'سعاد', originType: Marriage.outsideLabel, wifeInfo: 'القبيلة: العواقير');
    expect(wife.wifeInfo, 'القبيلة: العواقير');
    await s.addMarriage(husbandId: 9, wifeName: 'هند', originType: Marriage.outsideLabel, wifeInfo: 'القبيلة: المغاربة');
    await s.setWifeInfo(s.genealogy.marriageById(wife.id)!, 'القبيلة: العبيدات');
    await s.createWifeRecord(s.genealogy.marriagesOf(9).singleWhere((m) => m.wifeName == 'هند'), alive: true);

    await reconnect(s);
    expect((s.unsentCount, s.refusedCount), (0, 0));
    Marriage server(String name) => repo.marriages.values.singleWhere((m) => m.wifeName == name);
    expect(server('سعاد').wifeInfo, 'القبيلة: العبيدات');
    expect(server('هند').wifeInfo, isNull);
    expect(repo.persons[server('هند').wifeId]!.bio, 'القبيلة: المغاربة');
  });

  test('a write whose answer was lost is not applied twice', () async {
    final s = await open();
    repo.loseNextAnswer = true;
    final r = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    expect(r.message, kSavedOnDevice);
    expect(s.offline, isTrue);
    expect(onServer('يوسف'), hasLength(1), reason: 'it did arrive');

    await reconnect(s);
    expect(onServer('يوسف'), hasLength(1));
    expect(named(s, 'يوسف'), hasLength(1));
    expect(s.unsentCount, 0);
  });

  test('while answers keep getting lost, the new person is shown once', () async {
    final s = await open();
    repo.loseAnswers = true;
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    await s.refresh();
    await s.refresh();
    expect(onServer('يوسف'), hasLength(1));
    expect(named(s, 'يوسف'), hasLength(1), reason: 'the tree is not read while it may hold him already');

    repo.loseAnswers = false;
    await s.refresh();
    expect(named(s, 'يوسف').single.id, onServer('يوسف').single.id);
    expect(s.unsentCount, 0);
  });

  test('an app closed while a write was on its way does not show it twice', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    Map<String, dynamic>? onDisk;
    final box = cache.named('outbox_1');
    repo.onWrite = () => box.read().then((v) => onDisk = v);
    await reconnect(s);
    expect((onDisk!['ops'] as List).single['attempted'], isTrue);
  });

  test('a lost edit that never arrived is settled against what is there now', () async {
    final s = await open();
    final wife = s.marriages.firstWhere((m) => m.wifeId == null);
    repo.offline = true;
    await s.renameWife(wife, 'سعاد');
    expect(s.unsentCount, 1);
    repo.serverEditMarriage(Marriage.fromApi({...wife.toApi(), 'order': 9, 'version': wife.version + 1}));
    await reconnect(s);
    expect((s.unsentCount, s.refusedCount), (0, 0));
    expect(repo.marriages[wife.id]!.wifeName, 'سعاد');
    expect(s.genealogy.marriageById(wife.id)!.order, 9);
  });

  test('a late answer never hides what happened to the record since', () async {
    final s = await open();
    repo.loseNextAnswer = true;
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    final saved = onServer('يوسف').single;
    repo.serverEdit(saved.copyWith(nickname: 'الصديق', version: 2));
    await reconnect(s);
    expect(named(s, 'يوسف').single.nickname, 'الصديق');

    repo.loseNextAnswer = true;
    await s.addPerson(const Person(id: 0, firstName: 'هارون', fatherId: 7));
    repo.serverDelete(onServer('هارون').single.id);
    await reconnect(s);
    expect(named(s, 'هارون'), isEmpty, reason: 'deleted by someone else meanwhile');
    expect(s.unsentCount, 0);
  });

  test('two edits of one person follow each other without a conflict', () async {
    final s = await openThenLoseConnection();
    await s.setBio(9, 'نبذة');
    await s.setAlive({9: !s.genealogy.byId(9)!.isAlive});
    expect(s.genealogy.byId(9)!.bio, 'نبذة');

    final alive = s.genealogy.byId(9)!.isAlive;
    await reconnect(s);
    expect(s.refusedCount, 0);
    expect(repo.persons[9]!.bio, 'نبذة');
    expect(repo.persons[9]!.isAlive, alive);
  });

  test('someone changed another field meanwhile: both changes stay', () async {
    final s = await openThenLoseConnection();
    await s.setBio(9, 'نبذة من الجهاز');
    repo.serverEdit(repo.persons[9]!.copyWith(nickname: 'الشيخ', version: repo.persons[9]!.version + 1));

    await reconnect(s);
    expect(s.refusedCount, 0);
    expect(repo.persons[9]!.bio, 'نبذة من الجهاز');
    expect(repo.persons[9]!.nickname, 'الشيخ');
  });

  group('someone changed the same field meanwhile', () {
    late FamilyStore s;
    setUp(() async {
      s = await openThenLoseConnection();
      await s.setBio(9, 'نبذة من الجهاز');
      repo.serverEdit(repo.persons[9]!.copyWith(bio: 'نبذة من غيري', version: repo.persons[9]!.version + 1));
      await reconnect(s);
    });

    test('the user is asked, and the tree shows what is on the server', () {
      expect(s.unsentCount, 0);
      expect(s.refusedCount, 1);
      expect(s.unsent.single.current, {'bio': 'نبذة من غيري'});
      expect(s.genealogy.byId(9)!.bio, 'نبذة من غيري');
      expect(repo.persons[9]!.bio, 'نبذة من غيري');
    });

    test('keeping mine sends it', () async {
      await s.retryUnsent(s.unsent.single.key);
      expect(repo.persons[9]!.bio, 'نبذة من الجهاز');
      expect(s.unsent, isEmpty);
    });

    test('dropping mine leaves theirs', () async {
      await s.discardUnsent(s.unsent.single.key);
      await s.refresh();
      expect(repo.persons[9]!.bio, 'نبذة من غيري');
      expect(s.unsent, isEmpty);
    });
  });

  test('a refused write waits with what hangs on it, and the rest go through', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    final son = s.selectedId;
    await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: son));
    await s.setBio(9, 'نبذة');

    repo.failNextWrite = const ApiException(422, 'الاسم مكرر.');
    await reconnect(s);
    expect(s.refusedCount, 1);
    expect(s.unsent.first.error, 'الاسم مكرر.');
    expect(repo.persons[9]!.bio, 'نبذة');
    expect(onServer('يعقوب'), isEmpty);
    expect(named(s, 'يوسف'), isEmpty, reason: 'the tree shows no one who is not accepted');
    expect(named(s, 'يعقوب'), isEmpty);
    expect(s.selectedId, isNot(son));

    expect(s.unsentWith(s.unsent.first.key), 2);
    await s.retryUnsent(s.unsent.first.key);
    expect(s.unsent, isEmpty);
    expect(onServer('يعقوب').single.fatherId, onServer('يوسف').single.id);
  });

  test('what hangs on a refused write neither asks the server again nor holds up new ones', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    expect(s.canSendUnsent, isTrue);
    await s.addPerson(Person(id: 0, firstName: 'أفرايم', fatherId: named(s, 'يوسف').single.id));
    repo.failNextWrite = const ApiException(422, 'مرفوض');
    await reconnect(s);
    expect((s.refusedCount, s.unsentCount, s.canSendUnsent), (1, 1, false));

    final r = await s.addPerson(const Person(id: 0, firstName: 'هارون', fatherId: 7));
    expect(r.message, isNot(kSavedOnDevice));
    expect(onServer('هارون'), hasLength(1));
  });

  test('an update from the previous version opens offline on its old cache', () async {
    final online = await open();
    final old = (await cache.read())!;
    for (final added in ['events', 'locations', 'pending_count', 'hide_sensitive']) {
      expect(old.remove(added), isNotNull);
    }
    expect(old.keys.toSet(), {
      'format', 'owner', 'version', 'selected_id', 'pinned', 'synced_at', 'persons', 'marriages',
    }, reason: 'what Build 37 wrote');
    await cache.write(old);
    repo.offline = true;

    final s = await open();
    expect((s.state, s.offline), (LoadState.ready, true));
    expect(s.persons.length, online.persons.length);
    expect(s.events, isEmpty);
    expect((await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7))).message, kSavedOnDevice);
    await reconnect(s);
    expect(onServer('يوسف'), hasLength(1));
    expect(s.events, isNotEmpty);
  });

  test('on the web the unsent work is kept apart from the tree', () async {
    SharedPreferences.setMockInitialValues({});
    final web = PrefsSnapshotCache(await SharedPreferences.getInstance());
    final box = web.named('outbox_1');
    await web.write({'tree': 1});
    await box.write({'ops': 1});
    await web.clear();
    expect(await web.read(), isNull);
    expect(await web.named('outbox_1').read(), {'ops': 1});
  });

  test("a member's proposal waits for the connection, then for approval", () async {
    final s = await openThenLoseConnection(role: 'member');
    final r = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    expect(r.queued, isTrue);
    expect(r.message, kProposalSavedOnDevice);
    expect(named(s, 'يوسف'), isEmpty);
    expect(s.unsentCount, 1);

    repo.queueWrites = true;
    await reconnect(s);
    expect(s.unsent, isEmpty);
    expect(repo.writes.where((w) => w.containsKey('create')), hasLength(1));
  });

  // Owner, 2026-12-23: «اظافة وتعديل اسم زوجته او زوجة ثانية».
  test("a member's wife and her corrected name wait for the connection, then for approval", () async {
    final s = await openThenLoseConnection(role: 'member', branchRoot: 4);
    final wives = s.genealogy.marriagesOf(6).length;
    final added = await s.addWife(husbandId: 6, wifeName: 'سعاد', originType: Marriage.outsideLabel, wifeInfo: 'القبيلة: العواقير');
    expect((added.ok, added.queued, added.message), (true, true, kProposalSavedOnDevice));
    final m = s.genealogy.marriageById(103)!;
    final renamed = await s.renameWife(m, 'كريمة');
    expect((renamed.ok, renamed.queued, renamed.message), (true, true, kProposalSavedOnDevice));
    expect(s.genealogy.marriagesOf(6).length, wives, reason: 'it shows once approved');
    expect(s.genealogy.marriageById(103)!.wifeName, m.wifeName);
    expect(s.unsentCount, 2);

    // What is written about her, and her own record, stay with direct writers.
    expect(await s.setWifeInfo(m, 'أ'), isA<StoreResult>().having((r) => (r.ok, r.message), 'r', (false, kWifeDirectOnly)));
    // Outside his branch: refused at once.
    expect((await s.addWife(husbandId: 8, wifeName: 'هند', originType: Marriage.outsideLabel)).ok, isFalse);
    expect(s.unsentCount, 2);

    repo.queueWrites = true;
    await reconnect(s);
    expect(s.unsent, isEmpty);
    expect(repo.writes.where((w) => w.containsKey('propose_wife')).single, {
      'propose_wife': 6,
      'fields': {'wife_name': 'سعاد', 'origin_type': 'outside', 'wife_info': 'القبيلة: العواقير'},
    });
    expect(repo.writes.where((w) => w.containsKey('propose_marriage')).single['fields'], {'wife_name': 'كريمة'});
    expect(repo.marriages.values.where((x) => x.husbandId == 6), hasLength(wives));
  });

  test('a supervisor is told at once that a person is outside the branch', () async {
    final s = await openThenLoseConnection(role: 'branch_supervisor', branchRoot: 4);
    final out = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 9));
    expect(out.ok, isFalse);
    expect(out.message, 'خارج نطاق الفرع المخصص لك (فرع سالم فقط).');
    expect((await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7))).ok, isTrue);
    expect(s.unsentCount, 1);
  });

  test('signing out keeps what was not sent, for that account only', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    await s.clear();
    expect(cache.data, isNull);
    expect(s.unsent, isEmpty);

    repo.offline = false;
    final other = await open(id: 2);
    expect(other.unsent, isEmpty);
    expect(onServer('يوسف'), isEmpty);
    await other.clear();

    // Back under another role: the same person, so the work is still his.
    final mine = await open(role: 'branch_supervisor', branchRoot: 4);
    expect(mine.unsent, isEmpty);
    expect(onServer('يوسف'), hasLength(1));
  });

  test('a sign-out during a sync leaves nothing behind', () async {
    final s = await open();
    final sync = s.refresh();
    await s.clear();
    await sync;
    expect(s.persons, isEmpty);
    expect(cache.data, isNull);
  });

  test('a person not sent yet is simply dropped', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    final id = s.selectedId;
    await s.addPerson(Person(id: 0, firstName: 'يعقوب', fatherId: id));
    final r = await s.deletePerson(id);
    expect(r.message, 'تم حذف الاسم وذريته (2) وكل بياناتهم.');
    expect(s.unsent, isEmpty);
    expect(s.persons, hasLength(10));
  });

  test('where the phone is not on the device, an edit offline cannot erase it', () async {
    repo.maskedOnCard = ['phone', 'national_id'];
    final s = await openThenLoseConnection();
    expect(repo.persons[7]!.phone, isNotNull, reason: 'fixture sanity');
    final card = s.deviceCard(7)!;
    expect(card.can!.update, isTrue);
    expect(card.isMasked('phone'), isTrue);
    final phone = repo.persons[7]!.phone;
    await s.updatePerson(card, card.copyWith(nickname: 'الشيخ', phone: '1'));

    await reconnect(s);
    expect(repo.persons[7]!.nickname, 'الشيخ');
    expect(repo.persons[7]!.phone, phone);
  });

  test('a wife renamed, recorded and given her children, all offline', () async {
    final s = await openThenLoseConnection();
    final m = await s.addMarriage(husbandId: 9, wifeName: 'سعاد', originType: Marriage.outsideLabel);
    await s.renameWife(m, 'سعاد علي');
    final renamed = s.genealogy.marriageById(m.id)!;
    expect((await s.createWifeRecord(renamed, alive: true)).ok, isTrue);
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 9));
    await s.assignToMarriage([s.selected!], m.id);

    await reconnect(s);
    expect(s.unsent, isEmpty);
    final saved = repo.marriages.values.singleWhere((x) => x.husbandId == 9);
    expect(saved.wifeName, 'سعاد علي');
    expect(repo.persons[saved.wifeId]!.firstName, 'سعاد علي');
    expect(onServer('يوسف').single.marriageId, saved.id);
  });

  test('a child with his branch moved to another mother and his empty copy folded in, offline', () async {
    final s = await openThenLoseConnection();
    final old = await s.addMarriage(husbandId: 7, wifeName: 'سعاد', originType: Marriage.outsideLabel);
    final right = await s.addMarriage(husbandId: 7, wifeName: 'فاطمة', originType: Marriage.outsideLabel);
    await s.addPerson(Person(id: 0, firstName: 'أحمد', fatherId: 7, marriageId: old.id));
    final original = s.selected!.id;
    await s.addPerson(Person(id: 0, firstName: 'يوسف', fatherId: original));
    await s.addPerson(Person(id: 0, firstName: 'احمد', fatherId: 7, marriageId: right.id));
    final copy = s.selected!.id;

    expect((await s.assignToMarriage([s.genealogy.byId(original)!], right.id)).ok, isTrue);
    expect(s.emptyCopyOf(s.genealogy.byId(original)!)?.id, copy);
    expect(s.emptyCopyOf(s.genealogy.byId(copy)!), isNull, reason: 'the one with a son is no copy');
    expect((await s.mergePersons(copy, original)).ok, isTrue);
    expect(s.genealogy.childrenOfMarriage(right).map((p) => p.firstName), ['أحمد']);

    await reconnect(s);
    expect(s.unsent, isEmpty);
    final wife = repo.marriages.values.singleWhere((m) => m.husbandId == 7 && m.wifeName == 'فاطمة');
    final moved = onServer('أحمد').single;
    expect(moved.marriageId, wife.id);
    expect(onServer('احمد'), isEmpty);
    expect(onServer('يوسف').single.fatherId, moved.id);
  });

  test('a daughter\'s name corrected offline, here and in her husband\'s family', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'خديجه', gender: Gender.female, fatherId: 7));
    final daughter = s.selected!;
    final m = await s.addMarriage(husbandId: 9, wifeName: 'خديجه بنت فلان', originType: Marriage.insideLabel, wifeId: daughter.id);
    final r = await s.renamePerson(daughter, 'خديجة');
    expect((r.ok, r.message), (true, kSavedOnDevice));
    expect(s.genealogy.byId(daughter.id)!.firstName, 'خديجة');
    expect(s.genealogy.marriageById(m.id)!.wifeName, 'خديجة بنت فلان');

    await reconnect(s);
    expect(s.unsent, isEmpty);
    expect(onServer('خديجه'), isEmpty);
    expect(onServer('خديجة'), hasLength(1));
    expect(repo.marriages.values.singleWhere((x) => x.husbandId == 9).wifeName, 'خديجة بنت فلان');
  });

  test('a mother recorded on the child himself does not outlive the move', () async {
    final s = await open();
    final kid = s.persons.firstWhere((p) => p.fatherId != null);
    final m = await s.addMarriage(husbandId: kid.fatherId!, wifeName: 'فاطمة', originType: Marriage.outsideLabel);
    await s.addPerson(Person(id: 0, firstName: 'زينب', gender: Gender.female, fatherId: kid.fatherId));
    final mother = s.selected!;
    repo.serverEdit(repo.persons[kid.id]!.copyWith(motherId: mother.id));
    await s.refresh();
    expect(s.genealogy.motherOf(s.genealogy.byId(kid.id)!)?.id, mother.id);

    expect((await s.assignToMarriage([kid], m.id)).ok, isTrue);
    expect(repo.persons[kid.id]!.motherId, isNull);
    expect(repo.persons[kid.id]!.marriageId, m.id);
  });

  test('a save during a sync of earlier ones is sent too', () async {
    final s = await openThenLoseConnection();
    await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    repo.offline = false;
    final sync = s.refresh();
    await s.addPerson(const Person(id: 0, firstName: 'هارون', fatherId: 7));
    await sync;
    await s.refresh();
    expect(s.unsent, isEmpty);
    expect(onServer('يوسف'), hasLength(1));
    expect(onServer('هارون'), hasLength(1));
    expect(s.persons, hasLength(12));
  });
}
