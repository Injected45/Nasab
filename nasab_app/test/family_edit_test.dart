import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/family_card_screen.dart';
import 'package:nasab_app/screens/family_edit_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/widgets/family_card_view.dart';

import 'fakes/fake_family_repository.dart';
import 'fixtures/real_tree.dart';
import 'helpers.dart';

/// The family editor (owner, 2026-12-07): add a son or daughter under any
/// father of the tree, alive or deceased, delete one, add a wife.
void main() {
  late FamilyStore store;
  late FakeFamilyRepository repo;

  setUpAll(() async {
    // The real font, as on a phone: the card is laid out for it.
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
  });

  Future<void> open(WidgetTester tester, int id, {String role = 'super_admin', bool viaCard = false}) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    store = memoryStore(persons: t.persons, marriages: t.marriages, selectedId: 205);
    repo = fakeOf(store);
    await tester.pumpWidget(await testApp(store, role: role));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(Scaffold).first);
    if (viaCard) {
      openFamilyCard(ctx, id);
    } else {
      openFamilyEdit(ctx, id);
    }
    await tester.pumpAndSettle();
  }

  List<Map<String, dynamic>> creates() =>
      [for (final w in repo.writes) if (w.containsKey('create')) w['create'] as Map<String, dynamic>];

  Future<void> addChild(WidgetTester tester, Finder section, String button, String name, {bool flipAlive = false}) async {
    final add = find.descendant(of: section, matching: find.widgetWithText(OutlinedButton, button));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('child-name')), name);
    await tester.pumpAndSettle();
    if (flipAlive) {
      await tester.tap(find.byKey(const Key('child-alive')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
  }

  Finder sectionOf(String title) => find.ancestor(of: find.text(title), matching: find.byType(Card)).first;

  testWidgets('a son under the second wife: one create, the right father, batn, gender and status', (tester) async {
    await open(tester, 205);
    final selectedBefore = store.selected?.id;
    await addChild(tester, sectionOf('الزوجة: كاملة يونس فضيل محمود الشوبكي'), 'ابن', 'سالم');
    expect(creates(), hasLength(1));
    final c = creates().single;
    expect(c['first_name'], 'سالم');
    expect(c['gender'], 'male');
    expect(c['father_id'], 205);
    expect(c['marriage_id'], 136);
    expect(c['is_alive'], true);
    expect(store.selected?.id, selectedBefore, reason: 'adding must not move the selected person');
    expect(find.byKey(ValueKey('child-${store.genealogy.kidsOf(store.genealogy.byId(205)!).firstWhere((k) => k.firstName == 'سالم').id}')),
        findsOneWidget, reason: 'the new son shows under his mother at once');
  });

  testWidgets('a daughter recorded deceased when the switch is turned off', (tester) async {
    await open(tester, 205);
    await addChild(tester, sectionOf('الزوجة: رابحة عيسى معيوف'), 'بنت', 'زينب', flipAlive: true);
    final c = creates().single;
    expect(c['gender'], 'female');
    expect(c['marriage_id'], 135);
    expect(c['is_alive'], false);
  });

  testWidgets('above the two lines: no switch, and the child is recorded deceased', (tester) async {
    await open(tester, 2); // عبدالمطلب
    final add = find.widgetWithText(OutlinedButton, 'ابن').first;
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('child-alive')), findsNothing);
    await tester.enterText(find.byKey(const Key('child-name')), 'اسم');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
    expect(creates().single['is_alive'], false);
  });

  testWidgets('a man with nobody recorded still gets a place to add (306 يونس)', (tester) async {
    await open(tester, 306);
    expect(find.text('أبناؤه'), findsOneWidget);
    await addChild(tester, sectionOf('أبناؤه'), 'ابن', 'علي');
    final c = creates().single;
    expect(c['father_id'], 306);
    expect(c['marriage_id'], isNull);
  });

  testWidgets('a woman with nobody recorded: the child is recorded under her as mother (213 جميلة)', (tester) async {
    await open(tester, 213);
    expect(find.text('أبناؤها'), findsOneWidget);
    await addChild(tester, sectionOf('أبناؤها'), 'بنت', 'سعاد');
    final c = creates().single;
    expect(c['mother_id'], 213);
    expect(c['father_id'], isNull);
  });

  testWidgets('a woman: the child is recorded under her husband in that marriage', (tester) async {
    await open(tester, 29); // فاطمة، زوجة علي (33)
    await addChild(tester, sectionOf('الزوج: علي'), 'بنت', 'رقية');
    final c = creates().single;
    expect(c['father_id'], 33);
    expect(c['marriage_id'], 115);
  });

  testWidgets('delete: the confirm names the descendants, then the child is gone', (tester) async {
    await open(tester, 205);
    final g = store.genealogy;
    final victim = g.kidsOf(g.byId(205)!).firstWhere((k) => store.branchIds(k.id).length > 1,
        orElse: () => g.kidsOf(g.byId(205)!).first);
    final descendants = store.branchIds(victim.id).length - 1;
    final del = find.byKey(ValueKey('delete-${victim.id}'));
    await tester.ensureVisible(del);
    await tester.tap(del);
    await tester.pumpAndSettle();
    expect(find.textContaining('حذف «'), findsOneWidget);
    if (descendants > 0) expect(find.textContaining('ذريته ($descendants)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(store.genealogy.byId(victim.id), isNull);
    expect(find.byKey(ValueKey('child-${victim.id}')), findsNothing);
  });

  testWidgets('a branch supervisor adds but sees no delete', (tester) async {
    await open(tester, 205, role: 'branch_supervisor');
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'ابن'), findsWidgets);
  });

  testWidgets('add a wife with the same dialog as the person form', (tester) async {
    await open(tester, 205);
    final before = store.genealogy.marriagesOf(205).length;
    await tester.ensureVisible(find.byKey(const Key('add-wife')));
    await tester.tap(find.byKey(const Key('add-wife')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'زوجة ثالثة');
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
    final ms = store.genealogy.marriagesOf(205);
    expect(ms.length, before + 1);
    expect(ms.last.wifeName, 'زوجة ثالثة');
    expect(ms.last.originType, Marriage.outsideLabel);
    expect(find.text('الزوجة: زوجة ثالثة'), findsOneWidget);
  });

  testWidgets('the card screen opens the editor, on any family (عبدالمطلب too)', (tester) async {
    await open(tester, 2, viaCard: true);
    expect(find.text('تعديل الأسرة'), findsOneWidget);
    await tester.tap(find.text('تعديل الأسرة'));
    await tester.pumpAndSettle();
    expect(find.byType(FamilyEditScreen), findsOneWidget);
  });

  testWidgets('a member gets no editor', (tester) async {
    await open(tester, 205, role: 'member', viaCard: true);
    expect(find.text('مشاركة الصورة'), findsOneWidget);
    expect(find.text('تعديل الأسرة'), findsNothing);
  });

  testWidgets('a large family (3 wives × 15 children) still fits the card', (tester) async {
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    final ms = [
      for (var w = 0; w < 3; w++)
        Marriage(id: 9200 + w, husbandId: 205, wifeName: 'زوجة رقم ${w + 1} بنت فلان الفلاني', originType: Marriage.outsideLabel, order: 10 + w),
    ];
    final kids = [
      for (var w = 0; w < 3; w++)
        for (var i = 0; i < 15; i++)
          Person(
            id: 9300 + w * 20 + i,
            firstName: i.isEven ? 'عبدالرحمن' : 'عبدالمطلب',
            gender: i % 3 == 0 ? Gender.female : Gender.male,
            fatherId: 205,
            marriageId: 9200 + w,
            isAlive: i.isEven,
          ),
    ];
    final g = Genealogy([...t.persons, ...kids], [...t.marriages, ...ms]);
    await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(205)!), genealogy: g)));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(FamilyCardView)), FamilyCardView.size);
  });
}
