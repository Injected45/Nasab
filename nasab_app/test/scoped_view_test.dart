import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/accounts.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/domain/tree_cut.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';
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

  Future<FamilyStore> open(WidgetTester tester, int ceiling, {int? branch}) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cut = cutTree(t.persons, t.marriages, self: mahdi, ceiling: ceiling, branch: branch);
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

// Owner, 2026-12-22: wider step by step. His father's branch (عبدالله 205)
  // opens his brothers and theirs; his great-grandfather's (أبوفراج 152) the
  // brothers of his grandfather. Nothing beside them, and every number the same.
  for (final (branch, opens, shut) in [(205, brother, 197), (abuFaraj, 197, 120)]) {
    testWidgets('up to كعب with the branches of $branch: $opens in, $shut not', (tester) async {
      final store = await open(tester, kaab, branch: branch);
      final g = store.genealogy;
      expect(g.byId(opens), isNotNull);
      expect(g.byId(shut), isNull);
      expect(g.byId(opens)!.fatherId, whole.byId(opens)!.fatherId, reason: 'his father is there too');
      expect(g.generationDepth(opens), whole.generationDepth(opens), reason: 'counted from كعب as on the whole tree');
      expect(g.countsFromKaab(mahdi), whole.countsFromKaab(mahdi));
      for (final p in g.persons) {
        expect(g.ancestorsOf(p.id).map((a) => a.id), anyOf(contains(kaab), contains(29)), reason: 'every line ends on his: ${p.id}');
      }
      await everyTab(tester);
    });
  }

  test('the form and the list name each step as the server does', () {
    String label(int? branch, {int ceiling = abuFaraj}) => AccountRules.scopeLabel(
      role: AppRole.member, viewScope: 'line', linked: mahdi, viewRoot: ceiling, viewBranch: branch, branch: mahdi, byId: whole.byId);
    expect(label(null), 'يرى نسبه حتى أبوفراج وذريته');
    expect(label(205), 'يرى نسبه حتى أبوفراج وإخوته وفروعهم');
    expect(label(196), 'يرى نسبه حتى أبوفراج وأعمامه وفروعهم');
    expect(label(abuFaraj), 'يرى نسبه حتى أبوفراج وأعمام أبيه وفروعهم');
    expect(label(66, ceiling: kaab), startsWith('يرى نسبه حتى كعب وكل ذرية محمد'));
    // Above the ceiling or off his line: his own, as TreeScope finds it.
    expect(label(66), 'يرى نسبه حتى أبوفراج وذريته');
    int? keep(int? branch, int ceiling) =>
        AccountRules.branchFor(viewScope: 'line', linked: mahdi, ceiling: ceiling, branch: branch, byId: whole.byId);
    expect(keep(205, abuFaraj), 205);
    expect(keep(66, abuFaraj), isNull, reason: 'above the ceiling');
    expect(keep(brother, kaab), isNull, reason: 'not of his line');
    expect(keep(mahdi, kaab), isNull, reason: 'his own is none');
    expect(
      AccountRules.refusal(role: AppRole.member, linked: mahdi, viewScope: 'line', ceiling: abuFaraj, branch: 66, branchSent: true, g: whole),
      ('view_branch_person_id', 'الفروع التي يراها لا تعلو الجد الذي يرى نسبه حتى يبلغه.'),
    );
    expect(
      AccountRules.refusal(role: AppRole.member, linked: mahdi, viewScope: 'line', ceiling: abuFaraj, branch: brother, branchSent: true, g: whole),
      ('view_branch_person_id', 'هذا الاسم ليس من أجداده.'),
    );
    expect(AccountRules.refusal(role: AppRole.member, linked: mahdi, viewScope: 'line', ceiling: abuFaraj, branch: 66, g: whole), isNull,
        reason: 'an old value not sent is narrowed, not refused');
    // What the form counts is what the server would send.
    final seen = seenPart(t.persons, t.marriages, self: mahdi, ceiling: abuFaraj, branch: abuFaraj).persons;
    expect(seen, containsAll([brother, 197, 199, 193, 152]));
    expect(seen, isNot(contains(120)));
  });

// The same number as TreeScopeRealTest reads from /tree/snapshot: the form
  // counts what the server will send.
  test('up to محمد (66) with the branches of أبوفراج: the count the server sends, every link inside', () {
    final cut = cutTree(t.persons, t.marriages, self: mahdi, ceiling: 66, branch: abuFaraj);
    expect(seenPart(t.persons, t.marriages, self: mahdi, ceiling: 66, branch: abuFaraj).persons.length, 52);
    final ids = {for (final p in cut.persons) p.id};
    final marriages = {for (final m in cut.marriages) m.id};
    for (final p in cut.persons) {
      for (final link in [p.fatherId, p.motherId]) {
        if (link != null) expect(ids, contains(link), reason: '${p.id}');
      }
      if (p.marriageId != null) expect(marriages, contains(p.marriageId), reason: '${p.id}');
    }
  });

  // Seeing wider gives no more to add to, offline as on the server.
  test('a supervisor who sees the branches of أبوفراج still adds in his own alone, offline too', () async {
    final cut = cutTree(t.persons, t.marriages, self: mahdi, ceiling: kaab, branch: abuFaraj);
    final repo = FakeFamilyRepository(persons: cut.persons, marriages: cut.marriages)
      ..scope = cut.scope
      ..role = 'branch_supervisor';
    final me = Me.fromJson({
      ...meFor('branch_supervisor', branchRoot: mahdi),
      'linked_person_id': mahdi,
      'view_scope': 'line',
      'view_root_person_id': kaab,
      'view_branch_person_id': abuFaraj,
    });
    final s = FamilyStore(repo: repo, cache: MemorySnapshotCache())..attachMe(me);
    await s.start(owner: me.cacheOwner, preferredSelectedId: mahdi);
    repo.offline = true;
    await s.refresh();
    expect(s.offline, isTrue);
    expect(s.genealogy.byId(brother), isNotNull, reason: 'he sees his brother');
    final card = s.deviceCard(brother)!;
    expect((card.can!.update, card.can!.addChild), (false, false));
    final out = await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: brother));
    expect(out.ok, isFalse);
    expect(out.message, startsWith('خارج نطاق الفرع المخصص لك'));
    expect((await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: mahdi))).ok, isTrue);
  });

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
