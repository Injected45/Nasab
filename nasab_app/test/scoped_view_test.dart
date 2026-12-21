import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/accounts.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/state/family_store.dart';

import 'fixtures/real_tree.dart';
import 'fixtures/scoped_tree.dart';
import 'helpers.dart';

/// Owner, 2026-12-21: a subscriber sees his own line up to the ancestor the
/// super admin chose, and his own descendants; nobody beside them. On the real
/// tree, المهدي عبدالله محمد أبوفراج (219) up to أبوفراج (152) or up to كعب.
void main() {
  const mahdi = 219, abuFaraj = 152, kaab = 77, brother = 217;
  late RealTree t;
  late Genealogy whole;
  setUpAll(() async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    t = RealTree.load();
    whole = Genealogy(t.persons, t.marriages);
    expect(whole.byId(mahdi)!.firstName, 'المهدي', reason: 'fixture sanity');
    expect(whole.byId(abuFaraj)!.firstName, 'أبوفراج');
    expect(whole.kaab!.id, kaab);
  });

  Future<FamilyStore> open(WidgetTester tester, int ceiling) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cut = cutTree(t.persons, t.marriages, self: mahdi, ceiling: ceiling);
    final store = memoryStore(persons: cut.persons, marriages: cut.marriages, selectedId: mahdi);
    fakeOf(store).scope = cut.scope;
    await tester.pumpWidget(await testApp(store, role: 'member'));
    await tester.pumpAndSettle();
    return store;
  }

  /// Every tab, with nothing thrown.
  Future<void> everyTab(WidgetTester tester) async {
    for (final tab in ['الشجرة', 'القرابة', 'الإدارة', 'الرئيسية']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  }

  test('the form offers his fathers as ceilings: فاطمة and the Prophet ﷺ are refused, as on the server', () {
    final offered = [for (final p in whole.ancestorsUpToKaab(mahdi)) p.id];
    expect(offered, containsAll([33, 8, 2, kaab]));
    expect(offered, isNot(anyOf(contains(29), contains(4))));
    for (final ceiling in [29, 4]) {
      expect(
        AccountRules.refusal(role: AppRole.member, linked: mahdi, viewScope: 'line', ceiling: ceiling, g: whole),
        ('view_root_person_id', 'هذا الاسم ليس من أجداده.'),
      );
    }
    final up = cutTree(t.persons, t.marriages, self: mahdi, ceiling: 2);
    expect(up.persons.any((p) => p.id == 4), isTrue, reason: 'the Prophet ﷺ, under عبدالمطلب');
  });

  for (final (ceiling, name) in [(abuFaraj, 'أبوفراج'), (kaab, 'كعب')]) {
    testWidgets('up to $name: his line and his descendants only, counted as on the whole tree', (tester) async {
      final store = await open(tester, ceiling);
      final g = store.genealogy;
      expect(store.scope?.topId, ceiling);
      expect(g.byId(brother), isNull, reason: 'no brothers');
      expect(g.byId(whole.byId(mahdi)!.fatherId)!.firstName, 'عبدالله', reason: 'his father is there');
      expect(g.ancestorsOf(mahdi).last.id, ceiling, reason: 'and nobody above $name');
      // The line as «النسب» draws it: through فاطمة and the Prophet ﷺ when the
      // ceiling is above them (owner: «إلى رسول الله ﷺ إلى كعب»).
      final drawn = [for (final p in whole.lineFromRoot(whole.byId(mahdi)!)) p.id];
      expect([for (final p in g.lineFromRoot(g.byId(mahdi)!)) p.id], drawn.sublist(drawn.indexOf(ceiling)));
      expect(g.prophet != null, ceiling == kaab);
      expect(g.persons.length, lessThan(whole.persons.length ~/ 3));
      expect(g.generationDepth(mahdi), whole.generationDepth(mahdi), reason: 'his generation is the same number');
      expect(g.countsFromKaab(mahdi), whole.countsFromKaab(mahdi));
      expect(LivingBranches.canChoose(g, mahdi), LivingBranches.canChoose(whole, mahdi),
          reason: 'the living lines are known above the ceiling');
      await store.refresh();
      expect(fakeOf(store).scopesAsked, isNotEmpty);
      expect(fakeOf(store).scopesAsked, everyElement('cut-$mahdi-$ceiling'), reason: 'every delta names the part');
      expect(fakeOf(store).snapshotCalls, 1, reason: 'the same part: no reload');
      await everyTab(tester);
      expect(find.textContaining('يعقوب'), findsNothing);
    });
  }

  testWidgets('another part from the server: the whole tree is read again', (tester) async {
    final store = await open(tester, abuFaraj);
    final wider = cutTree(t.persons, t.marriages, self: mahdi, ceiling: kaab);
    final fake = fakeOf(store)..scope = wider.scope;
    fake.persons
      ..clear()
      ..addAll({for (final p in wider.persons) p.id: p});
    fake.marriages
      ..clear()
      ..addAll({for (final m in wider.marriages) m.id: m});
    final before = fake.snapshotCalls;
    await store.refresh();
    await tester.pumpAndSettle();
    expect(fake.snapshotCalls, before + 1, reason: '410 on the old part');
    expect(store.scope?.topId, kaab);
    expect(store.genealogy.ancestorsOf(mahdi).last.id, kaab);
  });
}
