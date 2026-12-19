import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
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
    tester.view.physicalSize = const Size(430, 4000);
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
    if (descendants > 0) {
      expect(find.textContaining('ذريته ($descendants)'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('delete-count')), '${descendants + 1}');
      await tester.pump();
    }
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
    await tester.scrollUntilVisible(find.byKey(const Key('add-wife')), 300, scrollable: find.byType(Scrollable).last);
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

  // Owner, 2026-12-10: every family with no wife can be given one, and a wife's
  // alive/deceased status is set from her section.
  List<Map<String, dynamic>> updates() =>
      [for (final w in repo.writes) if (w.containsKey('update')) w];

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  /// Taps the name of the wife of marriage [id]: what is written about her
  /// is shown, or hidden again.
  Future<void> tapWife(WidgetTester tester, int id) async {
    final name = find.text('الزوجة: ${store.genealogy.marriageById(id)!.wifeName}');
    await tester.ensureVisible(name);
    await tester.tap(name);
    await tester.pumpAndSettle();
  }

  testWidgets('children with no mother get a NEW wife: one marriage, every child moved under it', (tester) async {
    await open(tester, 136); // عبدالله: four sons, no wife recorded
    expect(repo.marriages.values.where((m) => m.husbandId == 136), isEmpty);
    await tapKey(tester, const Key('assign-mother'));
    await tapKey(tester, const Key('mother-new'));
    await tester.tap(find.widgetWithText(FilledButton, 'التالي'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'زوجة تجريبية');
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
    final m = repo.marriages.values.singleWhere((m) => m.husbandId == 136);
    expect(m.wifeName, 'زوجة تجريبية');
    expect({for (final u in updates()) u['update']}, {137, 138, 139, 140});
    expect({for (final u in updates()) (u['fields'] as Map)['marriage_id']}, {m.id});
    expect(find.text('الزوجة: زوجة تجريبية'), findsOneWidget);
    expect(find.byKey(const Key('assign-mother')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('children with no mother go to an EXISTING wife, only the ones ticked', (tester) async {
    await open(tester, 2); // عبدالمطلب: one wife (101) and many children with no mother
    await tapKey(tester, const Key('assign-mother'));
    expect(find.byKey(const ValueKey('mother-101')), findsOneWidget);
    await tapKey(tester, const ValueKey('mother-kid-6')); // untick العباس
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    final moved = {for (final u in updates()) u['update']};
    expect(moved, contains(5));
    expect(moved, isNot(contains(6)));
    expect({for (final u in updates()) (u['fields'] as Map)['marriage_id']}, {101});
    expect(repo.marriages.values.where((m) => m.husbandId == 2), hasLength(1), reason: 'no new wife');
  });

  Finder segment(int marriageId, String label) => find.descendant(
    of: find.byKey(ValueKey('wife-status-$marriageId')),
    matching: find.text(label),
  );

  testWidgets('a linked wife inside the lines: «حيّة / متوفاة» saves her status', (tester) async {
    await open(tester, 268); // صالح, wife مرزوقة linked to her record 294
    final before = store.genealogy.byId(294)!.isAlive;
    await tester.ensureVisible(segment(132, before ? 'متوفاة' : 'حيّة'));
    await tester.tap(segment(132, before ? 'متوفاة' : 'حيّة'));
    await tester.pumpAndSettle();
    expect(updates().single['update'], 294);
    expect((updates().single['fields'] as Map)['is_alive'], !before);
  });

  testWidgets('محمود الشوبكي: each of his three wives (name only) can be set deceased', (tester) async {
    await open(tester, 132);
    for (final m in [126, 127, 128]) {
      expect(find.byKey(ValueKey('wife-status-$m')), findsOneWidget, reason: 'marriage $m');
    }
    await tester.ensureVisible(segment(126, 'متوفاة'));
    await tester.tap(segment(126, 'متوفاة'));
    await tester.pumpAndSettle();
    final c = creates().single;
    expect(c['first_name'], 'الشاكة (أدرسية)');
    expect(c['gender'], 'female');
    expect(c['is_alive'], false);
    expect(c.containsKey('father_id'), isFalse);
    final m = repo.marriages[126]!;
    expect(m.wifeId, isNotNull);
    expect(store.genealogy.byId(m.wifeId)!.isAlive, isFalse);
    // Then she changes like any wife with a record.
    await tester.ensureVisible(segment(126, 'حيّة'));
    await tester.tap(segment(126, 'حيّة'));
    await tester.pumpAndSettle();
    expect(store.genealogy.byId(m.wifeId)!.isAlive, isTrue);
    expect(creates(), hasLength(1), reason: 'one record only');
  });

  testWidgets('a wife above the lines is deceased, fixed; a supervisor cannot create a record', (tester) async {
    await open(tester, 33); // علي: فاطمة الزهراء (marriage 115)
    final seg = tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('wife-status-115')));
    expect(seg.selected, {false});
    expect(seg.segments.first.enabled, isFalse, reason: '«حيّة» is disabled above the lines');
    expect(find.textContaining('متوفون ثابتاً'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await open(tester, 172, role: 'branch_supervisor');
    final s2 = tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('wife-status-120')));
    expect(s2.onSelectionChanged, isNull);
    expect(find.text('حالتها غير مسجّلة بعد؛ تسجيلها للإدارة العليا.'), findsWidgets);
  });

  testWidgets('notes about a wife: saved in her record, shown in the editor, never on the card', (tester) async {
    await open(tester, 268); // صالح, wife مرزوقة linked to her record 294
    await tapWife(tester, 132);
    await tapKey(tester, const ValueKey('wife-notes-edit-132'));
    await tester.enterText(find.byKey(const Key('wife-notes-field')), 'من بيت عبدالرسول، أم أولاده جميعاً');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(updates().single['update'], 294);
    expect((updates().single['fields'] as Map)['bio'], 'من بيت عبدالرسول، أم أولاده جميعاً');
    expect(find.text('من بيت عبدالرسول، أم أولاده جميعاً'), findsOneWidget);
    // The family card (the boxes shown outside) never carries the notes.
    await tester.pumpWidget(
      MaterialApp(
        home: FamilyCardView(card: FamilyCard.of(store.genealogy, store.genealogy.byId(268)!), genealogy: store.genealogy),
      ),
    );
    expect(find.textContaining('من بيت عبدالرسول'), findsNothing);
  });

  // Owner, 2026-12-19: «عند إضافة أم من خارج العائلة … مجال لكتابة معلومات عن
  // الأم مثل اسمها رباعي وقبيلتها».
  const info = 'الاسم الرباعي: سعاد علي حسن سالم\nالقبيلة: العواقير\nأم أولاده جميعاً';

  /// Fills the new-wife dialog, which is open, and adds her.
  Future<void> fillOutsideWife(WidgetTester tester, {String? name = 'سعاد'}) async {
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    if (name != null) await tester.enterText(find.widgetWithText(TextField, 'اسم الزوجة أو الأسرة'), name);
    await tester.enterText(find.byKey(const Key('wife-full-name')), 'سعاد علي حسن سالم');
    await tester.enterText(find.byKey(const Key('wife-tribe')), 'العواقير');
    await tester.enterText(find.byKey(const Key('wife-other')), 'أم أولاده جميعاً');
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
  }

  testWidgets('a wife from outside: her four-part name and tribe are asked for, kept, and shown only in the editor', (tester) async {
    await open(tester, 205);
    await tapKey(tester, const Key('add-wife'));
    expect(find.byKey(const Key('wife-tribe')), findsNothing, reason: 'a woman of the family has her own record');
    await fillOutsideWife(tester);
    final m = store.genealogy.marriagesOf(205).last;
    expect((m.wifeName, m.inside, m.wifeInfo), ('سعاد', false, info));
    expect(repo.marriages[m.id]!.wifeInfo, info);
    // out of sight until her name is tapped, and again after another tap
    expect(find.textContaining('العواقير'), findsNothing);
    expect(find.text('معلومات الزوجة'), findsNothing);
    await tapWife(tester, m.id);
    expect(find.text(info), findsOneWidget);
    await tapWife(tester, m.id);
    expect(find.textContaining('العواقير'), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        home: FamilyCardView(card: FamilyCard.of(store.genealogy, store.genealogy.byId(205)!), genealogy: store.genealogy),
      ),
    );
    expect(find.textContaining('سعاد'), findsWidgets);
    expect(find.textContaining('العواقير'), findsNothing);
    expect(find.textContaining('سعاد علي حسن'), findsNothing);
  });

  testWidgets('her four-part name alone is enough; with no name at all nothing is lost', (tester) async {
    await open(tester, 205);
    final before = store.genealogy.marriagesOf(205).length;
    await tapKey(tester, const Key('add-wife'));
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wife-tribe')), 'العواقير');
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
    expect(find.text('يرجى إدخال اسم الزوجة.'), findsOneWidget);
    expect(find.text('العواقير'), findsOneWidget, reason: 'the dialog stays, with what was typed');
    expect(store.genealogy.marriagesOf(205), hasLength(before));
    await fillOutsideWife(tester, name: null);
    expect(store.genealogy.marriagesOf(205).last.wifeName, 'سعاد علي حسن سالم');
  });

  testWidgets('back to «داخل العائلة»: what was typed about an outside wife is not sent', (tester) async {
    await open(tester, 205);
    await tapKey(tester, const Key('add-wife'));
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'اسم الزوجة أو الأسرة'), 'سعاد');
    await tester.enterText(find.byKey(const Key('wife-tribe')), 'العواقير');
    await tester.tap(find.text('داخل العائلة'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await tester.pumpAndSettle();
    final m = store.genealogy.marriagesOf(205).last;
    expect((m.wifeName, m.inside, m.wifeInfo), ('سعاد', true, null));
    // a wife of the family: her status or a link to her record comes first
    await tapWife(tester, m.id);
    expect(find.textContaining('حدّد حالتها أولاً'), findsOneWidget);
  });

  testWidgets('the new mother of children who had none keeps her information too', (tester) async {
    await open(tester, 136);
    await tapKey(tester, const Key('assign-mother'));
    await tapKey(tester, const Key('mother-new'));
    await tester.tap(find.widgetWithText(FilledButton, 'التالي'));
    await tester.pumpAndSettle();
    await fillOutsideWife(tester);
    expect(repo.marriages.values.singleWhere((m) => m.husbandId == 136).wifeInfo, info);
  });

  testWidgets('on a short phone with the keyboard open the dialog scrolls', (tester) async {
    await open(tester, 205);
    await tapKey(tester, const Key('add-wife'));
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('من خارجها'));
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('wife-other')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wife-other')).hitTestable(), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'إضافة').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wife from outside already recorded by name: a supervisor writes about her, with no record made', (tester) async {
    await open(tester, 172, role: 'branch_supervisor'); // شريفة (marriage 120), name only
    await tapWife(tester, 120);
    await tapKey(tester, const ValueKey('wife-notes-edit-120'));
    await tester.enterText(find.byKey(const Key('wife-notes-field')), info);
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(repo.marriages[120]!.wifeInfo, info);
    expect(repo.marriages[120]!.wifeName, 'شريفة');
    expect(find.text(info), findsOneWidget);
    expect(creates(), isEmpty);
  });

  testWidgets('when she gets a record, what was written about her moves into it', (tester) async {
    await open(tester, 132);
    await tapWife(tester, 126);
    await tapKey(tester, const ValueKey('wife-notes-edit-126'));
    await tester.enterText(find.byKey(const Key('wife-notes-field')), info);
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(segment(126, 'متوفاة'));
    await tester.tap(segment(126, 'متوفاة'));
    await tester.pumpAndSettle();
    final m = repo.marriages[126]!;
    expect(m.wifeInfo, isNull);
    expect(repo.persons[m.wifeId]!.bio, info);
    expect(find.text(info), findsOneWidget);
    // and it is edited there from now on
    await tapKey(tester, const ValueKey('wife-notes-edit-126'));
    await tester.enterText(find.byKey(const Key('wife-notes-field')), 'القبيلة: أدرسية');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(repo.persons[m.wifeId]!.bio, 'القبيلة: أدرسية');
    expect(repo.marriages[126]!.wifeInfo, isNull);
  });

  testWidgets('a record made by an older app, which left the text behind: nothing is hidden, and it can be erased', (tester) async {
    await open(tester, 132);
    await store.setWifeInfo(store.genealogy.marriageById(126)!, 'القبيلة: الأدارسة');
    final r = await repo.createPerson({'first_name': 'الشاكة', 'gender': 'female', 'is_alive': false, 'bio': 'من زاوية'});
    final id = (r as Applied).person.id;
    await repo.updateMarriage(126, {'wife_id': id}, repo.marriages[126]!.version);
    await store.refresh();
    await tester.pumpAndSettle();
    await tapWife(tester, 126);
    expect(find.text('من زاوية\nالقبيلة: الأدارسة'), findsOneWidget);

    await tapKey(tester, const ValueKey('wife-notes-edit-126'));
    await tester.enterText(find.byKey(const Key('wife-notes-field')), '');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(repo.persons[id]!.bio, anyOf(isNull, isEmpty));
    expect(repo.marriages[126]!.wifeInfo, isNull);
    expect(find.text('لا معلومات بعد.'), findsOneWidget);
  });

  // Owner, 2026-12-19: «تجعل المعلومات تظهر عند الضغط على حقل الأم ولا تكون
  // ظاهرة إلا بعد الضغط على الحقل».
  testWidgets('a tap on one wife shows what is written about her alone; a husband has no such tap', (tester) async {
    await open(tester, 132); // محمود الشوبكي: three wives
    expect(find.text('اضغط اسم الزوجة لتظهر معلوماتها.'), findsOneWidget);
    final wives = store.genealogy.marriagesOf(132);
    expect(wives.length, 3);
    for (final m in wives) {
      expect(find.byKey(ValueKey('wife-notes-${m.id}')), findsNothing);
    }
    await tapWife(tester, wives[1].id);
    // her name is above the panel, and the panel above her status
    final panel = find.byKey(ValueKey('wife-notes-${wives[1].id}'));
    expect(panel, findsOneWidget);
    expect(find.byKey(ValueKey('wife-notes-${wives[0].id}')), findsNothing);
    expect(find.byKey(ValueKey('wife-notes-${wives[2].id}')), findsNothing);
    expect(tester.getTopLeft(panel).dy, lessThan(tester.getTopLeft(find.byKey(ValueKey('wife-status-${wives[1].id}'))).dy));

    final woman = store.genealogy.persons.firstWhere((p) => p.gender == Gender.female && store.genealogy.marriagesOfWife(p.id).isNotEmpty);
    await open(tester, woman.id);
    expect(find.text('اضغط اسم الزوجة لتظهر معلوماتها.'), findsNothing);
    expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
  });

  Future<void> rename(WidgetTester tester, int marriageId, String name) async {
    await tapKey(tester, ValueKey('wife-rename-$marriageId'));
    await tester.enterText(find.byKey(const Key('wife-name-field')), name);
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
  }

  testWidgets('a wife is renamed from her section', (tester) async {
    await open(tester, 172); // شريفة (marriage 120), name only
    await rename(tester, 120, 'شريفة سالم');
    expect(repo.marriages[120]!.wifeName, 'شريفة سالم');
    expect(find.text('الزوجة: شريفة سالم'), findsOneWidget);
    expect(updates(), isEmpty, reason: 'no record to rename');
  });

  testWidgets('a wife given a record from her name: the record is renamed with her', (tester) async {
    await open(tester, 132);
    await tester.ensureVisible(segment(126, 'متوفاة'));
    await tester.tap(segment(126, 'متوفاة'));
    await tester.pumpAndSettle();
    final wifeId = repo.marriages[126]!.wifeId!;
    await rename(tester, 126, 'الشاكة الأدرسية');
    expect(repo.marriages[126]!.wifeName, 'الشاكة الأدرسية');
    expect(repo.persons[wifeId]!.firstName, 'الشاكة الأدرسية');
  });

  testWidgets('a woman of the family linked to her record keeps her own name', (tester) async {
    await open(tester, 268); // مرزوقة, linked to her record 294
    final own = store.genealogy.byId(294)!.firstName;
    await rename(tester, 132, 'مرزوقة عبدالرسول');
    expect(repo.marriages[132]!.wifeName, 'مرزوقة عبدالرسول');
    expect(repo.persons[294]!.firstName, own);
  });
}
