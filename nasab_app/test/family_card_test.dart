import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/family_card_screen.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/wife_info_screen.dart';
import 'package:nasab_app/widgets/family_card_view.dart';

import 'fakes/fake_family_repository.dart';

import 'fixtures/real_tree.dart';
import 'helpers.dart';

void main() {
  late Genealogy g;

  setUpAll(() async {
    // The real font, so a layout overflow found here is one a phone would show.
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
  });

  group('FamilyCard.of over the real tree', () {
    test('every child once, nobody else, sons and daughters apart', () {
      for (final p in g.persons) {
        final card = FamilyCard.of(g, p);
        final ids = [
          for (final b in card.branches) ...[...b.sons, ...b.daughters].map((k) => k.id),
        ];
        expect(ids.toSet().length, ids.length, reason: '${p.id}: a child shown twice');
        expect(ids.toSet(), g.kidsOf(p).map((k) => k.id).toSet(),
            reason: '${p.id}: the card must hold exactly his or her children (no grandchildren)');
        for (final b in card.branches) {
          expect(b.sons.every((k) => k.gender != Gender.female), isTrue, reason: '${p.id}: a girl among the sons');
          expect(b.daughters.every((k) => k.gender == Gender.female), isTrue, reason: '${p.id}: a boy among the daughters');
        }
      }
    });

    test('a man: one branch per marriage, in order, childless wives included', () {
      for (final p in g.persons.where((p) => p.gender != Gender.female)) {
        final card = FamilyCard.of(g, p);
        final marriages = g.marriagesOf(p.id);
        final withWife = card.branches.where((b) => !b.unclassified).toList();
        expect(withWife.map((b) => b.marriage!.id).toList(), marriages.map((m) => m.id).toList(), reason: '${p.id}');
        for (final b in withWife) {
          expect(b.spouseName, b.marriage!.wifeName);
          final kids = [...b.sons, ...b.daughters];
          expect(kids.every((k) => k.marriageId == b.marriage!.id), isTrue,
              reason: '${p.id}: a child under the wrong wife');
        }
      }
    });

    test('the Prophet ﷺ: twelve wives, Khadija with two sons and four daughters', () {
      final card = FamilyCard.of(g, g.byId(4)!);
      expect(card.spouseCount, 12);
      final khadija = card.branches.first;
      expect(khadija.spouseName, startsWith('خديجة'));
      expect(khadija.sons.map((k) => k.firstName), ['القاسم', 'عبدالله']);
      expect(khadija.daughters.length, 4);
      expect(card.branches.last.sons.map((k) => k.firstName), ['إبراهيم']);
    });

    test('a woman: her husband and their children', () {
      final card = FamilyCard.of(g, g.byId(29)!); // فاطمة
      expect(card.mainIsFemale, isTrue);
      expect(card.branches.single.spouseName, 'علي');
      expect(card.sonCount, 3);
      expect(card.daughterCount, 2);
    });

    test('children recorded under no marriage get their own branch', () {
      final card = FamilyCard.of(g, g.byId(2)!); // عبدالمطلب
      expect(card.branches.length, 2);
      expect(card.branches.last.unclassified, isTrue);
      expect(card.branches.last.childCount, 16);
    });
  });

  testWidgets('every family in the real tree fits the card without overflow', (tester) async {
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final people = g.persons.where((p) => g.kidsOf(p).isNotEmpty || g.marriagesOf(p.id).isNotEmpty || g.marriagesOfWife(p.id).isNotEmpty);
    for (final p in people) {
      await tester.pumpWidget(
        MaterialApp(home: FamilyCardView(key: ValueKey(p.id), card: FamilyCard.of(g, p), genealogy: g)),
      );
      expect(tester.takeException(), isNull, reason: 'the card of ${p.id} ${p.firstName}');
      expect(tester.getSize(find.byType(FamilyCardView)), FamilyCardView.size);
    }
  });

  testWidgets('a black band marks every deceased person on the card, and only them', (tester) async {
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final p = g.byId(205)!; // عبدالله: six of his children are deceased (dictated 2026-12-07)
    final card = FamilyCard.of(g, p);
    await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: card, genealogy: g)));
    final drawn = [
      p,
      g.byId(p.fatherId)!, // his father, above him
      g.motherOf(p)!, // and beside him his mother
      for (final b in card.branches) ...[if (b.spouse != null) b.spouse!, ...b.sons, ...b.daughters],
    ];
    final deceased = drawn.where((x) => !x.isAlive).length;
    final bands = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_MourningRibbon');
    // +1: the sample in the legend.
    expect(bands, findsNWidgets(deceased + 1));
    expect(card.branches.expand((b) => [...b.sons, ...b.daughters]).where((k) => !k.isAlive).map((k) => k.firstName).toSet(),
        {'أبوفراج', 'محمد', 'الشريف', 'نصيب', 'سالمة', 'يونس'});
  });

  testWidgets('the person card opens the family card with a share button', (tester) async {
    await pumpApp(tester);
    final ctx = tester.element(find.byType(Scaffold).first);
    openPerson(ctx, 7);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('عرض بطاقة الأسرة'), 200);
    await tester.tap(find.text('عرض بطاقة الأسرة'));
    await tester.pumpAndSettle();
    expect(find.byType(FamilyCardScreen), findsOneWidget);
    expect(find.text('مشاركة الصورة'), findsOneWidget);
    expect(find.textContaining('أسرة '), findsWidgets);
  });

  group('who may be marked alive (owner, 2026-12-07)', () {
    test('the two roots are الشوبكي and عبدالمولى بن عبدالمولى, both sons of عبدالمولى (128)', () {
      expect(LivingBranches.roots, {129, 130});
      expect(g.ancestorsOf(130).take(2).map((p) => p.firstName).toList(), ['الشوبكي', 'عبدالمولى']);
      expect(g.ancestorsOf(129).take(3).map((p) => p.firstName).toList(), ['عبدالمولى', 'عبدالمولى', 'عبدالمولى']);
      expect(g.byId(130)!.fatherId, 128);
      expect(g.byId(129)!.fatherId, 128);
    });

    test('everyone under the two, at every level, is choosable (owner: «جميع من تحت هذه الأسماء»)', () {
      final under = g.persons.where((p) => g.ancestorsOf(p.id).any((a) => a.id == 129 || a.id == 130)).toList();
      expect(under.length, greaterThan(100));
      for (final p in under) {
        expect(LivingBranches.canChoose(g, p.id), isTrue, reason: '${p.id} ${p.firstName}');
      }
      // الشوبكي's other children, not only محمود (132)
      for (final id in [131, 132, 133, 134, 135]) {
        expect(LivingBranches.canChoose(g, id), isTrue, reason: '$id');
      }
      expect(LivingBranches.canChoose(g, 128), isFalse, reason: 'their father is above them');
    });

    test('the whole line above them is fixed and deceased; everyone alive is choosable', () {
      final above = {
        for (final r in LivingBranches.roots) ...g.ancestorsOf(r).skip(1).map((p) => p.id),
      };
      expect(above, containsAll([128, 127, 126, 66, 33, 118]));
      for (final id in above) {
        expect(LivingBranches.canChoose(g, id), isFalse, reason: '$id is above the two roots');
        expect(g.byId(id)!.isAlive, isFalse, reason: '$id is above the two roots and must be deceased');
      }
      for (final p in g.persons.where((p) => p.isAlive)) {
        expect(LivingBranches.canChoose(g, p.id), isTrue, reason: '${p.id} ${p.firstName} is alive');
      }
      expect(LivingBranches.canChoose(g, 4), isFalse); // the Prophet ﷺ
      expect(LivingBranches.canChoose(g, 129), isTrue);
      expect(LivingBranches.canChoose(g, 130), isTrue);
      expect(LivingBranches.canChoose(g, 132), isTrue);
      expect(LivingBranches.canChoose(g, 174), isTrue); // كاملة, wife of عبدالله (205)
      for (final k in g.kidsOf(g.byId(205)!)) {
        expect(LivingBranches.canChoose(g, k.id), isTrue, reason: '${k.id}');
      }
    });

    test('a wife from outside the tree, married into the branch, is choosable', () {
      final t = RealTree.load();
      final wife = Person(id: 9001, firstName: 'زوجة', gender: Gender.female, isAlive: false);
      Marriage to(int husband) =>
          Marriage(id: 9100, husbandId: husband, wifeName: 'زوجة', originType: Marriage.outsideLabel, order: 9, wifeId: 9001);
      final g2 = Genealogy([...t.persons, wife], [...t.marriages, to(205)]);
      expect(LivingBranches.canChoose(g2, 9001), isTrue);
      final g3 = Genealogy([...t.persons, wife], [...t.marriages, to(4)]);
      expect(LivingBranches.canChoose(g3, 9001), isFalse, reason: 'married to the Prophet ﷺ, outside the branch');
    });
  });

  group('the alive/deceased sheet on the card screen', () {
    Future<FakeFamilyRepository> open(WidgetTester tester, int id, {String role = 'super_admin'}) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = RealTree.load();
      final store = memoryStore(persons: t.persons, marriages: t.marriages);
      await tester.pumpWidget(await testApp(store, role: role));
      await tester.pumpAndSettle();
      openFamilyCard(tester.element(find.byType(Scaffold).first), id);
      await tester.pumpAndSettle();
      return fakeOf(store);
    }

    testWidgets('saves only what changed, and the ribbon follows', (tester) async {
      final repo = await open(tester, 205);
      final before = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_MourningRibbon').evaluate().length;
      await tester.tap(find.text('تعيين الأحياء والمتوفين'));
      await tester.pumpAndSettle();
      expect(find.text('لا تغييرات'), findsOneWidget);
      final yunus = find.byKey(const ValueKey('alive-306'));
      await tester.scrollUntilVisible(yunus, 120,
          scrollable: find.descendant(of: find.byType(AliveSheet), matching: find.byType(Scrollable)));
      await tester.tap(find.descendant(of: yunus, matching: find.byType(Switch)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ (1)'));
      await tester.pumpAndSettle();
      final updates = repo.writes.where((w) => w.containsKey('update')).toList();
      expect(updates, hasLength(1));
      expect(updates.single['update'], 306);
      expect(updates.single['fields'], {'is_alive': true});
      final after = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_MourningRibbon').evaluate().length;
      expect(after, before - 1, reason: 'يونس is alive now: his ribbon is gone');
    });

    // 133 عائشة بنت الشوبكي (no children recorded), 268 صالح (of عبدالمولى's line), 130 الشوبكي himself
    for (final id in [133, 268, 130]) {
      testWidgets('the option on the card of $id (under الشوبكي and عبدالمولى, even with no children)', (tester) async {
        await open(tester, id);
        expect(find.text('تعيين الأحياء والمتوفين'), findsOneWidget);
      });
    }

    testWidgets('no option on a card of the line above the two roots', (tester) async {
      await open(tester, 2); // عبدالمطلب
      expect(find.text('مشاركة الصورة'), findsOneWidget);
      expect(find.text('تعيين الأحياء والمتوفين'), findsNothing);
    });

    testWidgets('a member gets no option', (tester) async {
      await open(tester, 205, role: 'member');
      expect(find.text('مشاركة الصورة'), findsOneWidget);
      expect(find.text('تعيين الأحياء والمتوفين'), findsNothing);
    });
  });

  group('the chain under the card title stops at الشوبكي and عبدالمولى (owner, 2026-12-07)', () {
    test('his two examples, word for word', () {
      expect(CardNasab.of(g, g.byId(205)!), 'عبدالله محمد أبوفراج محمود الشوبكي');
      expect(CardNasab.of(g, g.byId(268)!), 'صالح أدم عقوب علي عبدالمولى عبدالمولى');
    });

    test('every person of the two lines, and nobody else', () {
      for (final p in g.persons) {
        final ids = g.ancestorsOf(p.id).map((a) => a.id).toList();
        final nasab = CardNasab.of(g, p);
        if (ids.contains(130)) {
          expect(nasab, endsWith('الشوبكي'), reason: '${p.id} is of الشوبكي\'s line');
          expect(nasab.split('الشوبكي').length, 2, reason: '${p.id}: nothing after الشوبكي');
        } else if (ids.contains(129)) {
          expect(nasab, endsWith('عبدالمولى عبدالمولى'), reason: '${p.id} is of the line of عبدالمولى (129)');
          expect(nasab, isNot(endsWith('عبدالمولى عبدالمولى عبدالمولى')), reason: '${p.id}: one عبدالمولى too many');
        } else {
          final line = g.ancestorsUpToKaab(p.id).length;
          expect(nasab, g.nasabOf(p.id, limit: line < 7 ? line : 7), reason: '${p.id} is outside both lines');
        }
      }
    });

    test('near كعب it ends at him, with no name above (owner, 2026-12-19)', () {
      Person named(String name) => g.ancestorsOf(205).firstWhere((p) => p.firstName == name);
      expect(CardNasab.of(g, named('هاشم')), 'هاشم عبد مناف قصي حكيم مرة كعب');
      expect(CardNasab.of(g, named('عبدالمطلب')), 'عبدالمطلب هاشم عبد مناف قصي حكيم مرة كعب');
      expect(CardNasab.of(g, g.kaab!), 'كعب');
      for (final p in g.persons) {
        if (g.isAboveKaab(p.id)) continue;
        final shown = g.ancestorsUpToKaab(p.id);
        if (shown.last.id != g.kaab!.id) continue; // a line that does not reach him
        expect(CardNasab.of(g, p), isNot(contains('لؤي')), reason: '${p.id}');
      }
    });

    testWidgets('the card draws it', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(205)!), genealogy: g)));
      expect(find.text('عبدالله محمد أبوفراج محمود الشوبكي'), findsOneWidget);
      expect(find.textContaining('الشوبكي عبدالمولى'), findsNothing);
    });
  });

  // Owner, 2026-12-10: the card's frame reaches the edges of the phone, on any
  // phone; the shared image keeps its fixed size.
  testWidgets('every family fits a short and a tall card (the phone shapes) without overflow', (tester) async {
    tester.view.physicalSize = const Size(1320, 3450);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final people = g.persons.where((p) => g.kidsOf(p).isNotEmpty || g.marriagesOf(p.id).isNotEmpty || g.marriagesOfWife(p.id).isNotEmpty);
    for (final h in [FamilyCardView.minHeight, FamilyCardView.maxHeight]) {
      for (final p in people) {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topCenter,
              child: FamilyCardView(key: ValueKey('$h-${p.id}'), card: FamilyCard.of(g, p), genealogy: g, height: h),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'height $h, the card of ${p.id} ${p.firstName}');
      }
    }
  });

  for (final phone in const [Size(393, 852), Size(412, 915), Size(430, 932)]) {
    testWidgets('on a ${phone.width.toInt()}×${phone.height.toInt()} phone the card spans the screen width', (tester) async {
      await pumpApp(tester, size: phone);
      openFamilyCard(tester.element(find.byType(Scaffold).first), 7);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(FamilyCardView));
      expect(card.width, closeTo(phone.width, 1.5));
      expect(card.left, closeTo(0, 1));
    });
  }

  testWidgets('the shared image keeps its fixed size (1320 × 2868) whatever the screen', (tester) async {
    await pumpApp(tester, size: const Size(393, 852));
    openFamilyCard(tester.element(find.byType(Scaffold).first), 7);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(FamilyCardScreen));
    final gg = ctx.read<FamilyStore>().genealogy;
    final bytesFuture = familyCardPng(ctx, FamilyCard.of(gg, gg.byId(7)!), gg);
    await tester.pump();
    final bytes = (await tester.runAsync(() => bytesFuture))!;
    // PNG header: width and height, big-endian, at bytes 16 and 20.
    int be(int at) => (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3];
    expect((be(16), be(20)), (1320, 2868));
    await tester.pumpAndSettle();
    expect(find.byType(FamilyCardView), findsOneWidget, reason: 'the off-screen copy is gone');
  });

  group('the upward card (owner, 2026-12-10)', () {
    Person baras() => g.persons.singleWhere((p) => p.nickname == 'برعاص');

    test('from برعاص down to the person, one generation a row, brothers beside each', () {
      final top = baras();
      var count = 0;
      for (final p in g.persons) {
        final a = AncestryCard.of(g, p);
        final under = p.id != top.id && g.isUnder(p.id, top.id);
        if (!under) continue; // برعاص and his line: the Prophet's card, below
        expect(a, isNotNull, reason: '${p.id} ${p.firstName}');
        if (a == null) continue;
        count++;
        expect(a.toProphet, isFalse);
        expect(a.levels.first.person.id, top.id);
        expect(a.levels.last.person.id, p.id);
        for (var i = 1; i < a.levels.length; i++) {
          final x = a.levels[i].person;
          expect(x.fatherId ?? x.motherId, a.levels[i - 1].person.id, reason: '${p.id}: the line is unbroken');
          final sibs = a.levels[i].siblings;
          expect(sibs.map((s) => s.id), isNot(contains(x.id)));
          if (i < a.levels.length - 1 && x.gender == Gender.male) {
            expect(sibs.where((s) => s.gender == Gender.female), isEmpty, reason: 'uncles are brothers (a woman on the line has her sisters)');
          }
        }
        expect(a.levels.first.siblings, isEmpty);
      }
      expect(count, greaterThan(150));
    });

    test('برعاص and the men of his line go up to رسول الله ﷺ, through فاطمة with علي beside her', () {
      final top = baras();
      final a = AncestryCard.of(g, top)!;
      expect(a.toProphet, isTrue);
      final prophet = a.levels.first.person;
      expect(g.isProphet(prophet), isTrue);
      expect(a.levels.last.person.id, top.id);
      final fatima = a.levels[1];
      expect(fatima.person.gender, Gender.female);
      expect(g.kidsOf(prophet).map((k) => k.id), contains(fatima.person.id));
      expect(fatima.siblings.any((s) => s.gender == Gender.female), isTrue, reason: 'her sisters too');
      final hasan = a.levels[2].person;
      expect(fatima.partner?.id, hasan.fatherId, reason: 'علي beside فاطمة');
      expect(fatima.partnerName, g.nameOf(g.byId(hasan.fatherId)!));
      // the line is unbroken: each one is a child of the one above
      for (var i = 1; i < a.levels.length; i++) {
        expect(g.kidsOf(a.levels[i - 1].person).map((k) => k.id), contains(a.levels[i].person.id));
      }
      // every man of the line between has the same card, cut at him
      for (final l in a.levels.skip(1)) {
        final b = AncestryCard.of(g, l.person)!;
        expect(b.toProphet, isTrue);
        expect(b.levels.map((x) => x.person.id), a.levels.map((x) => x.person.id).take(b.levels.length));
      }
      expect(AncestryCard.of(g, prophet), isNull);
      expect(AncestryCard.of(g, g.byId(33)!), isNull, reason: 'علي is beside the line, not on it');
    });

    testWidgets('the family card of برعاص is titled with his title', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final top = baras();
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, top), genealogy: g)));
      expect(find.text('نسب محمد الملقب برعاص'), findsOneWidget);
      expect(find.textContaining('أسرة محمد'), findsNothing);
      await tester.pumpWidget(MaterialApp(home: AncestryCardView(card: AncestryCard.of(g, top)!, genealogy: g)));
      expect(find.text('نسب محمد الملقب برعاص'), findsOneWidget);
      expect(find.text('الأجيال حتى رسول الله ﷺ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('the mother is named from the marriage he was born of', () {
      final a = AncestryCard.of(g, g.byId(216)!)!; // a child of عبدالله (205) and كاملة (marriage 136)
      expect(a.motherName, g.marriageById(136)!.wifeName);
      expect(a.levels.last.siblings.any((s) => s.gender == Gender.female), isTrue, reason: 'her sisters too');
    });

    testWidgets('every upward card of the tree fits a short and a tall card', (tester) async {
      tester.view.physicalSize = const Size(1320, 3450);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      for (final h in [FamilyCardView.minHeight, FamilyCardView.maxHeight]) {
        for (final p in g.persons) {
          final full = AncestryCard.of(g, p);
          if (full == null) continue;
          for (final a in [full, full.bare]) {
            await tester.pumpWidget(
              MaterialApp(
                home: Align(
                  alignment: Alignment.topCenter,
                  child: AncestryCardView(key: ValueKey('$h-${p.id}-${a.lineOnly}'), card: a, genealogy: g, height: h),
                ),
              ),
            );
            expect(tester.takeException(), isNull, reason: 'height $h, ${p.id} ${p.firstName}, line only ${a.lineOnly}');
          }
        }
      }
    });

    Future<FamilyStore> openCard(WidgetTester tester, int id) async {
      final t = RealTree.load();
      final store = memoryStore(persons: t.persons, marriages: t.marriages, selectedId: id);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      openFamilyCard(tester.element(find.byType(Scaffold).first), id);
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets('the card screen switches between the family and the line to برعاص; sharing follows', (tester) async {
      final store = await openCard(tester, 216);
      expect(find.byType(FamilyCardView), findsOneWidget);
      await tester.tap(find.text('النسب إلى برعاص'));
      await tester.pumpAndSettle();
      expect(find.byType(AncestryCardView), findsOneWidget);
      expect(find.byType(FamilyCardView), findsNothing);
      expect(find.text('بطاقة النسب'), findsWidgets);
      expect(tester.takeException(), isNull);
      final ctx = tester.element(find.byType(FamilyCardScreen));
      final gg = store.genealogy;
      final p = gg.byId(216)!;
      final bytesFuture = familyCardPng(ctx, FamilyCard.of(gg, p), gg, up: AncestryCard.of(gg, p));
      await tester.pump();
      final bytes = (await tester.runAsync(() => bytesFuture))!;
      int be(int at) => (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3];
      expect((be(16), be(20)), (1320, 2868));
      await tester.pumpAndSettle();
    });

    test('without details: the names of the line alone, from برعاص down to the person', () {
      final a = AncestryCard.of(g, g.byId(216)!)!;
      final b = a.bare;
      expect(b.lineOnly, isTrue);
      expect(b.levels.map((l) => l.person.id), a.levels.map((l) => l.person.id));
      expect(b.levels.expand((l) => l.siblings), isEmpty);
      expect(b.motherName, isNull);
      expect(b.mother, isNull);
    });

    testWidgets('the upward card has a choice: with details, or the line alone', (tester) async {
      final store = await openCard(tester, 216);
      expect(find.byKey(const Key('ancestry-detail')), findsNothing, reason: 'only on the upward card');
      await tester.tap(find.text('النسب إلى برعاص'));
      await tester.pumpAndSettle();
      final gg = store.genealogy;
      final a = AncestryCard.of(gg, gg.byId(216)!)!;
      final line = {for (final l in a.levels) gg.nameOf(l.person)};
      final sister = a.levels.last.siblings.firstWhere((s) => !line.contains(gg.nameOf(s)));
      expect(find.text(gg.nameOf(sister)), findsWidgets);
      expect(find.text(a.shownMotherName!), findsOneWidget);

      await tester.tap(find.text('بدون تفاصيل'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(gg.nameOf(sister)), findsNothing);
      expect(find.text(a.shownMotherName!), findsNothing);
      for (final l in a.levels.skip(1)) {
        expect(find.text(gg.nameOf(l.person)), findsWidgets, reason: 'every man on the line is named');
      }

      await tester.tap(find.text('بالتفاصيل'));
      await tester.pumpAndSettle();
      expect(find.text(gg.nameOf(sister)), findsWidgets);
    });

    testWidgets('برعاص himself: the switch goes up to رسول الله ﷺ, with and without details', (tester) async {
      await openCard(tester, baras().id);
      await tester.tap(find.text('النسب إلى رسول الله ﷺ'));
      await tester.pumpAndSettle();
      expect(find.byType(AncestryCardView), findsOneWidget);
      expect(find.text('فاطمة'), findsWidgets);
      await tester.tap(find.text('بدون تفاصيل'));
      await tester.pumpAndSettle();
      expect(find.text('فاطمة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a name on the card opens his own card; back returns (owner, 2026-12-10)', (tester) async {
      final store = await openCard(tester, 132);
      final gg = store.genealogy;
      final kid = gg.kidsOf(gg.byId(132)!).firstWhere((k) => gg.kidsOf(k).isNotEmpty);
      expect(find.byKey(const ValueKey('card-open-132')), findsNothing, reason: 'the person of the card is not a link');
      await tester.tap(find.byKey(ValueKey('card-open-${kid.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(2));
      expect(find.text('أسرة ${gg.nameOf(kid)}'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // and on from there, down to his own son's family
      final grandson = gg.kidsOf(kid).first;
      await tester.tap(find.byKey(ValueKey('card-open-${grandson.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(3));
      // and up again: his father stands above him on his card (owner, 2026-12-10)
      expect(find.text('والده ${gg.nameOf(kid)}'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('card-open-${kid.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(4));
      expect(find.text('أسرة ${gg.nameOf(kid)}'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsOneWidget);
      expect(find.text('أسرة ${gg.nameOf(gg.byId(132)!)}'), findsOneWidget);
    });

    testWidgets('from the upward card a name opens his upward card, the same way shown', (tester) async {
      final store = await openCard(tester, 216);
      final gg = store.genealogy;
      await tester.tap(find.text('النسب إلى برعاص'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('بدون تفاصيل'));
      await tester.pumpAndSettle();
      final father = gg.byId(gg.byId(216)!.fatherId)!;
      await tester.tap(find.byKey(ValueKey('card-open-${father.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(2));
      expect(find.text('نسب ${gg.nameOf(father)}'), findsOneWidget);
      final shown = tester.widget<AncestryCardView>(find.byType(AncestryCardView));
      expect(shown.card.main.id, father.id);
      expect(shown.card.lineOnly, isTrue);
    });

    testWidgets('the family card shows the father above, and nothing above the first ancestor', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final p = g.byId(132)!;
      final father = g.byId(p.fatherId)!;
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, p), genealogy: g, onOpen: (_) {})));
      expect(find.text('والده ${g.nameOf(father)}'), findsOneWidget);
      expect(find.byKey(ValueKey('card-open-${father.id}')), findsOneWidget);
      final root = g.persons.firstWhere((x) => x.fatherId == null && x.motherId == null && g.kidsOf(x).isNotEmpty);
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, root), genealogy: g)));
      expect(find.textContaining('والده'), findsNothing);
      expect(find.textContaining('والدها'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shared image has no links', (tester) async {
      final p = g.byId(132)!;
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, p), genealogy: g)));
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('card-open-')), findsNothing);
    });

    testWidgets('no switch for someone outside the line of برعاص', (tester) async {
      await openCard(tester, 33); // علي بن أبي طالب
      expect(find.byKey(const Key('card-direction')), findsNothing);
    });
  });
  // Owner, 2026-12-26: a wife of the family showed her whole lineage in her box,
  // in tiny letters; her own name, with the family's emblem in the medallion.
  group('a wife who is a daughter of the family', () {
    testWidgets('her name alone and the emblem; a wife from outside keeps her name as written', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // عبدالله (205): رابحة عيسى معيوف (a record with no parents) and كاملة, daughter of يونس (170).
      final card = FamilyCard.of(g, g.byId(205)!);
      expect([for (final b in card.branches) if (!b.unclassified) (b.shownSpouseName, b.fromFamily)],
          [('رابحة عيسى معيوف', false), ('كاملة', true)]);
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: card, genealogy: g)));
      expect(find.text('كاملة'), findsOneWidget);
      expect(find.text('كاملة يونس فضيل محمود الشوبكي'), findsNothing);
      expect(find.text('رابحة عيسى معيوف'), findsOneWidget);
      // كاملة, and above him his mother مريم, a daughter of the family too.
      expect(find.text('والدته مريم'), findsOneWidget);
      expect(find.byKey(const Key('family-emblem')), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('مرزوقة on the card of صالح, and the marriage keeps her full name', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(268)!), genealogy: g)));
      expect(find.text('مرزوقة'), findsOneWidget);
      expect(find.textContaining('بنت عبدالرسول'), findsNothing);
      expect(find.byKey(const Key('family-emblem')), findsOneWidget);
      expect(g.marriageById(132)!.wifeName, 'مرزوقة بنت عبدالرسول محمود المبروك محمود الشوبكي');
    });

    testWidgets('beside his father on the upward card, his mother the same way', (tester) async {
      tester.view.physicalSize = const Size(1320, 3450);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final a = AncestryCard.of(g, g.byId(216)!)!; // a child of عبدالله (205) and كاملة (marriage 136)
      expect((a.levels[a.levels.length - 2].shownPartnerName, a.levels[a.levels.length - 2].partnerFromFamily), ('كاملة', true));
      await tester.pumpWidget(MaterialApp(home: AncestryCardView(card: a, genealogy: g)));
      expect(find.text('كاملة'), findsOneWidget);
      // كاملة beside his father, and مريم beside his grandfather.
      expect(find.byKey(const Key('family-emblem')), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
  // Owner, 2026-12-26: «عند الضغط على الزوجة من نفس العائلة فقط يحولني الى
  // عائلتها ابوها واخوتها … اما الزوجة من خارج العائله … يعرض البطاقة بحجم
  // الشاشه بعرض ماكتب عنها وعن سيرتها».
  group('a tap on a wife', () {
    Future<FamilyStore> openOn(WidgetTester tester, int id, {List<Marriage> marriages = const []}) async {
      final t = RealTree.load();
      final store = memoryStore(persons: t.persons, marriages: [...t.marriages, ...marriages], selectedId: id);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      openFamilyCard(tester.element(find.byType(Scaffold).first), id);
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets('a daughter of the family opens her father\'s family, her brothers and sisters', (tester) async {
      final store = await openOn(tester, 205);
      final gg = store.genealogy;
      // كاملة (174), daughter of يونس (170): not her own card, where she would
      // only stand in her husband's place.
      expect(find.byKey(const ValueKey('card-open-174')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('card-open-170')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(2));
      expect(find.text('أسرة ${gg.nameOf(gg.byId(170)!)}'), findsOneWidget);
      expect(find.byKey(const ValueKey('card-open-174')), findsOneWidget, reason: 'she is among his daughters');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wife from outside: what is written about her, on a card the size of the screen', (tester) async {
      final store = await openOn(tester, 205);
      final gg = store.genealogy;
      expect(find.byKey(const ValueKey('card-open-307')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('card-wife-135'))); // رابحة عيسى معيوف
      await tester.pumpAndSettle();
      expect(find.byType(WifeInfoScreen), findsOneWidget);
      expect(find.byKey(const Key('wife-info-card')), findsOneWidget);
      expect(tester.getSize(find.byKey(const Key('wife-info-card'))).width, greaterThan(370));
      expect(find.text('رابحة عيسى معيوف'), findsOneWidget);
      expect(find.text('زوجة ${gg.nameOf(gg.byId(205)!)}'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen), findsOneWidget);
    });

    testWidgets('her four-part name and tribe as written in «تعديل الأسرة»; or that nothing is written yet', (tester) async {
      await openOn(tester, 205, marriages: [
        const Marriage(
          id: 9001,
          husbandId: 205,
          wifeName: 'سعاد',
          originType: Marriage.outsideLabel,
          order: 9,
          wifeInfo: 'الاسم الرباعي: سعاد علي حسن سالم\nالقبيلة: العواقير\nأم أولاده جميعاً',
        ),
        const Marriage(id: 9002, husbandId: 205, wifeName: 'هند', originType: Marriage.outsideLabel, order: 10),
      ]);
      await tester.tap(find.byKey(const ValueKey('card-wife-9001')));
      await tester.pumpAndSettle();
      expect(find.text('الاسم الرباعي: سعاد علي حسن سالم'), findsOneWidget);
      expect(find.text('القبيلة: العواقير'), findsOneWidget);
      expect(find.text('أم أولاده جميعاً'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-wife-9002')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wife-info-empty')), findsOneWidget);
    });

    testWidgets('a husband on a woman\'s card still opens his own', (tester) async {
      await openOn(tester, 174); // كاملة, wife of عبدالله (205)
      await tester.tap(find.byKey(const ValueKey('card-open-205')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(2));
    });

    testWidgets('on the upward card his mother leads the same way', (tester) async {
      final store = await openOn(tester, 216); // a child of عبدالله (205) and كاملة
      await tester.tap(find.text('النسب إلى برعاص'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('card-open-174')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('card-open-170')));
      await tester.pumpAndSettle();
      final shown = tester.widget<AncestryCardView>(find.byType(AncestryCardView));
      expect(shown.card.main.id, 170);
      expect(store.genealogy.byId(170)!.firstName, isNotEmpty);
    });

    // Owner, 2026-12-26: «أسرة المبروك والده محمود يفترض تعرض زوجة محمود والتي
    // هي أم المبروك وهكذا لكل الفروع والأصول».
    testWidgets('beside «والده محمود» on the card of المبروك, his mother; a tap opens what is written about her', (tester) async {
      await openOn(tester, 145);
      expect(find.text('والده محمود'), findsOneWidget);
      expect(find.text('والدته الشاكة (أدرسية)'), findsOneWidget);
      expect(find.textContaining('جازية'), findsNothing, reason: 'his father\'s other wives are not his mother');
      await tester.tap(find.byKey(const ValueKey('card-wife-126')));
      await tester.pumpAndSettle();
      expect(find.byType(WifeInfoScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mother of the family: her name alone, and her father\'s family on a tap', (tester) async {
      await openOn(tester, 219); // المهدي, a son of عبدالله (205) and كاملة
      expect(find.text('والدته كاملة'), findsOneWidget);
      expect(find.byKey(const Key('family-emblem')), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('card-open-170')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen, skipOffstage: false), findsNWidgets(2));
    });

    test('on the upward card every father has the mother of the next beside him, where she is recorded', () {
      String? beside(AncestryCard a, int id) =>
          a.levels.singleWhere((l) => l.person.id == id).shownPartnerName;
      final a = AncestryCard.of(g, g.byId(219)!)!;
      expect(beside(a, 205), 'كاملة');
      expect(beside(a, g.byId(205)!.fatherId!), 'مريم');
      expect(beside(a, 132), 'خطرية (برعصيه - عريق - مشري)');
      for (final p in g.persons) {
        final up = AncestryCard.of(g, p);
        if (up == null) continue;
        for (var i = 0; i + 1 < up.levels.length; i++) {
          final l = up.levels[i];
          if (l.person.gender == Gender.female) continue;
          expect(l.partnerName, motherOnCard(g, up.levels[i + 1].person)?.name);
        }
      }
    });

    testWidgets('the shared image leads nowhere', (tester) async {
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(145)!), genealogy: g)));
      expect(find.text('والدته الشاكة (أدرسية)'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('card-')), findsNothing);
    });
  });
}
