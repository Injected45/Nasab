import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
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
    expect(s.selected.id, 7);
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
    final r = await s.createPerson({'first_name': 'يوسف', 'father_id': 7});

    expect(r, isA<Applied>());
    expect(s.genealogy.search('يوسف'), isNotEmpty);
  });

  test('a queued addition leaves the tree unchanged and bumps pending', () async {
    repo.queueWrites = true;
    final s = make();
    await s.start();
    final r = await s.createPerson({'first_name': 'يوسف', 'father_id': 7});

    expect(r, isA<Queued>());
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
}
