import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/state/family_store.dart';

import '../fakes/fake_family_repository.dart';

void main() {
  late FakeFamilyRepository repo;
  late MemorySnapshotCache cache;

  FamilyStore make() => FamilyStore(repo: repo, cache: cache);

  setUp(() {
    repo = FakeFamilyRepository();
    cache = MemorySnapshotCache();
  });

  test('cold start downloads the snapshot and becomes ready', () async {
    final s = make();
    expect(s.state, LoadState.loading);
    await s.start(preferredSelectedId: 7);

    expect(s.state, LoadState.ready);
    expect(s.persons.length, 10);
    expect(s.selected!.id, 7);
    expect(s.offline, isFalse);
    expect(repo.snapshotCalls, 1);
    expect(s.events, isNotEmpty);
    expect(s.locations['طرابلس'], 2);
    expect(cache.data!['version'], repo.version);
  });

  test('warm start renders the cache, then syncs with a delta', () async {
    await make().start();
    repo.serverEdit(repo.persons[9]!.copyWith(currentPlace: 'مصراتة', version: 2));

    final s = make();
    await s.start();
    expect(repo.snapshotCalls, 1, reason: 'no second full download');
    expect(repo.changesCalls, 1);
    expect(s.genealogy.byId(9)!.currentPlace, 'مصراتة');
  });

  test('a deleted person disappears and selection falls back to the father', () async {
    final s = make();
    await s.start(preferredSelectedId: 10);
    repo.serverDelete(10);

    await s.refresh();
    expect(s.genealogy.byId(10), isNull);
    expect(s.selectedId, 3, reason: 'father of the merged record');
  });

  test('410 triggers a full reload', () async {
    final s = make();
    await s.start();
    repo.gone = true;
    await s.refresh();
    expect(repo.snapshotCalls, 2);
    expect(s.state, LoadState.ready);
  });

  test('offline with a cache stays usable and flags offline', () async {
    await make().start();
    repo.offline = true;

    final s = make();
    await s.start();
    expect(s.state, LoadState.ready);
    expect(s.offline, isTrue);
    expect(s.persons.length, 10);
  });

  test('offline without a cache is an error with an Arabic message', () async {
    repo.offline = true;
    final s = make();
    await s.start();
    expect(s.state, LoadState.error);
    expect(s.error, 'تعذر الاتصال بالخادم، تحقق من الاتصال.');
  });

  test('selection survives restarts', () async {
    final s = make();
    await s.start();
    s.select(5);
    await Future<void>.delayed(Duration.zero);

    final again = make();
    await again.start(preferredSelectedId: 7);
    expect(again.selectedId, 5);
  });

  test('adding a person applies and refreshes the tree', () async {
    final s = make();
    await s.start();
    final r = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));

    expect(r.ok, isTrue);
    expect(r.queued, isFalse);
    expect(s.genealogy.search('يوسف'), isNotEmpty);
    expect(s.selected!.firstName, 'يوسف');
  });

  test('a queued addition leaves the tree unchanged and bumps pending', () async {
    repo.queueWrites = true;
    final s = make();
    await s.start();
    final r = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));

    expect(r.queued, isTrue);
    expect(r.message, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');
    expect(s.persons.length, 10);
  });

  test('clear() forgets the cached tree on logout', () async {
    final s = make();
    await s.start();
    await s.clear();
    expect(cache.data, isNull);
    expect(s.persons, isEmpty);
  });

  test('known places ignore the unspecified bucket', () async {
    final s = make();
    await s.start();
    expect(s.knownPlaceCount, s.locations.length);
    repo.persons.updateAll((_, p) => p.copyWith(currentPlace: null));
    await s.refresh();
    expect(s.locations, {'غير محدد': 10});
    expect(s.knownPlaceCount, 0);
  });

  // Final review #2: another account's cached (unmasked) tree must not load.
  test('a cache written for another account is discarded', () async {
    await make().start(owner: 'u1:branch_supervisor:s');
    final s = make();
    await s.start(owner: 'u2:member:m', preferredSelectedId: 9);
    expect(repo.snapshotCalls, 2, reason: 'full reload, not a delta on the old tree');
    expect(repo.changesCalls, 0);
    expect(s.selectedId, 9, reason: 'old selection discarded with the cache');
    expect(cache.data!['owner'], 'u2:member:m');
  });

  // The Prophet's foster brothers once vanished from the app: snapshot rows
  // arrived without the biography, the places and the source.
  test('the biography, places and source reach the store and survive a warm start', () async {
    final server = repo.persons[4]!;
    expect(server.bio, isNotEmpty, reason: 'fixture sanity');
    expect(repo.persons[7]!.phone, isNotNull, reason: 'fixture sanity');

    final first = make();
    await first.start();
    final warm = make();
    await warm.start();
    expect(repo.snapshotCalls, 1, reason: 'the second start came from the cache');

    for (final store in [first, warm]) {
      final p = store.genealogy.byId(4)!;
      expect(p.bio, server.bio);
      expect(p.birthPlace, server.birthPlace);
      expect(p.burialPlace, server.burialPlace);
      expect(p.verificationSource, server.verificationSource);
      expect(store.genealogy.byId(7)!.phone, isNull, reason: 'a snapshot row never carries the phone');
    }
  });

  test('the text of a person edited elsewhere arrives with the delta', () async {
    final s = make();
    await s.start();
    repo.serverEdit(repo.persons[9]!.copyWith(bio: 'نبذة جديدة', burialPlace: 'درنة', version: 2));
    await s.refresh();
    expect(s.genealogy.byId(9)!.bio, 'نبذة جديدة');
    expect(s.genealogy.byId(9)!.burialPlace, 'درنة');
  });

  // What a device holds from before the biography was cached: rows without the
  // text and no layout marker. A delta never re-sends unchanged rows, so only
  // a full reload can fill them.
  Future<void> writeOldLayoutCache() async {
    final first = make();
    await first.start(preferredSelectedId: 7);
    first.select(5);
    await Future<void>.delayed(Duration.zero);
    final old = cache.data!..remove('format');
    for (final row in (old['persons'] as List).cast<Map<String, dynamic>>()) {
      for (final f in ['bio', 'birth_place', 'burial_place', 'verification_source']) {
        row.remove(f);
      }
    }
    cache.data = old;
  }

  test('a cache from an older layout reloads the whole tree once and keeps the selection', () async {
    await writeOldLayoutCache();
    expect(repo.snapshotCalls, 1);

    final s = make();
    await s.start();
    expect(repo.snapshotCalls, 2, reason: 'a delta would never re-send the unchanged rows');
    expect(repo.changesCalls, 0);
    expect(s.genealogy.byId(4)!.bio, repo.persons[4]!.bio);
    expect(s.genealogy.byId(4)!.verificationSource, repo.persons[4]!.verificationSource);
    expect(s.selectedId, 5, reason: 'the user keeps their place');
    expect(cache.data!['format'], FamilyStore.cacheFormat);

    final again = make();
    await again.start();
    expect(repo.snapshotCalls, 2, reason: 'back to ordinary deltas');
    expect(repo.changesCalls, 1);
  });

  test('a cache from an older layout is still usable offline', () async {
    await writeOldLayoutCache();
    repo.offline = true;

    final s = make();
    await s.start();
    expect(s.state, LoadState.ready);
    expect(s.offline, isTrue);
    expect(s.persons.length, 10);
  });

  // Ported from the local store: a child entered under a woman is her child.
  test('a child entered under a woman is linked to her as his mother', () async {
    repo.persons[20] = const Person(id: 20, firstName: 'مريم', gender: Gender.female, fatherId: 7);
    final s = make();
    await s.start();
    await s.addPerson(const Person(id: 0, firstName: 'عيسى', fatherId: 20));

    final sent = repo.writes.last['create'] as Map<String, dynamic>;
    expect(sent['mother_id'], 20);
    expect(sent.containsKey('father_id'), isFalse);
  });

  test('adding a father above a root links him and selects him', () async {
    final s = make();
    await s.start();
    final r = await s.addFatherOf(1, 'هاشم');
    expect(r.ok, isTrue);
    expect(s.genealogy.byId(1)!.fatherId, s.selected!.id);
    expect(s.selected!.firstName, 'هاشم');
  });

  test('deleting a person removes the whole branch', () async {
    final s = make();
    await s.start(preferredSelectedId: 9);
    final r = await s.deletePerson(5); // مختار → إبراهيم → خالد
    expect(r.ok, isTrue);
    expect(r.message, 'تم حذف الاسم وذريته (3) وكل بياناتهم.');
    expect(s.genealogy.byId(9), isNull);
    expect(s.selectedId, isNot(9));
  });
}
