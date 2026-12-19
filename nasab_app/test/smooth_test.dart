import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/admin_screen.dart';
import 'package:nasab_app/screens/dashboard_screen.dart';
import 'package:nasab_app/screens/kinship_screen.dart';
import 'package:nasab_app/screens/tree_screen.dart';
import 'package:nasab_app/state/family_store.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';
import 'fixtures/real_tree.dart';
import 'helpers.dart';

/// What keeps the app light: work that was measured to make it stutter must
/// not come back.
void main() {
  group('the store', () {
    late FakeFamilyRepository repo;
    late MemorySnapshotCache cache;

    Future<FamilyStore> open({String? owner}) async {
      final s = FamilyStore(repo: repo, cache: cache)..attachMe(Me.fromJson(meJson));
      await s.start(owner: owner, preferredSelectedId: 7);
      return s;
    }

    setUp(() {
      repo = FakeFamilyRepository();
      cache = MemorySnapshotCache();
    });

    test('a sync that brought nothing keeps the same tree; any change makes a new one', () async {
      final s = await open();
      final before = s.genealogy;
      await s.refresh();
      expect(identical(s.genealogy, before), isTrue);

      repo.serverEdit(repo.persons[9]!.copyWith(currentPlace: 'مصراتة', version: 2));
      await s.refresh();
      expect(identical(s.genealogy, before), isFalse);
      expect(s.genealogy.byId(9)!.currentPlace, 'مصراتة');
    });

    test('a name added without a connection is in the tree at once', () async {
      final s = await open();
      final before = s.genealogy;
      repo.offline = true;
      await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
      expect(identical(s.genealogy, before), isFalse);
      expect(s.genealogy.childrenOf(7).map((p) => p.firstName), contains('يوسف'));
    });

    test('choosing the same name again changes nothing', () async {
      final s = await open();
      var told = 0;
      s.addListener(() => told++);
      s.select(7);
      expect(told, 0);
      s.select(5);
      expect(told, 1);
    });

    test('the chosen name is saved alone, opens again, and belongs to its account', () async {
      final s = await open(owner: '1:a');
      s.select(5, pin: true);
      await Future<void>.delayed(Duration.zero);
      expect(cache.data!['selected_id'], 7, reason: 'the tree file was not written again');

      repo.offline = true;
      final again = await open(owner: '1:a');
      expect((again.selectedId, again.isPinned(5)), (5, true));

      repo.offline = false;
      expect((await open(owner: '2:a')).selectedId, 7);
    });

    test('signing out forgets the chosen name', () async {
      final s = await open();
      s.select(5);
      await s.clear();
      expect(await cache.named('selection').read(), isNull);
    });
  });

  testWidgets('a page that is not shown rests, and is up to date when it is opened', (tester) async {
    final store = await pumpApp(tester);
    bool moves(Type page) =>
        TickerMode.valuesOf(tester.element(find.byType(page, skipOffstage: false))).enabled;
    expect(
      [for (final p in [DashboardScreen, TreeScreen, KinshipScreen, AdminScreen]) moves(p)],
      [true, false, false, false],
    );

    // Changed while the tree page is hidden.
    store.select(5);
    final name = store.genealogy.byId(5)!;
    fakeOf(store).serverEdit(name.copyWith(firstName: 'عبدالباسط', version: name.version + 1));
    await store.refresh();
    await tester.pumpAndSettle();
    final title = find.text('المحدد: عبدالباسط', skipOffstage: false);
    expect(title, findsNothing);

    await tester.tap(find.text('الشجرة'));
    await tester.pump();
    expect(title, findsOneWidget, reason: 'in the first frame, not after it');
    await tester.pumpAndSettle();
    expect(moves(TreeScreen), isTrue);
    expect(moves(DashboardScreen), isFalse);
  });

  testWidgets('searching by one letter builds the rows on the screen, and the last is reached', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    final store = memoryStore(persons: t.persons, marriages: t.marriages, selectedId: 66);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'م');
    await tester.pumpAndSettle();
    final found = store.genealogy.search('م');
    expect(found.length, greaterThan(200));
    expect(find.text('${found.length}'), findsOneWidget);
    expect(tester.widgetList(find.byType(ListTile, skipOffstage: false)).length, lessThan(40));

    final last = find.text('#${found.last.id}');
    await tester.scrollUntilVisible(last, 500, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
    // scrollUntilVisible moves the row out from under the bottom bar only in the
    // next frame.
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(store.selectedId, found.last.id);
  });
}
