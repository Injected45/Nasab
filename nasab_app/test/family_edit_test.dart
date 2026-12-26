import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/family_card_screen.dart';
import 'package:nasab_app/screens/family_edit_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/widgets/family_card_view.dart';

import 'fakes/fake_auth_api.dart';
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

  Future<void> open(
    WidgetTester tester,
    int id, {
    String role = 'super_admin',
    bool viaCard = false,
    List<Person> morePersons = const [],
    List<Marriage> moreMarriages = const [],
  }) async {
    tester.view.physicalSize = const Size(430, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    store = memoryStore(
      persons: [...t.persons, ...morePersons],
      marriages: [...t.marriages, ...moreMarriages],
      selectedId: 205,
    );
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

  // Owner, 2026-12-23: «كيف يمكن لاي عضو ان يظيف ابن او بنت بموافقة الادارة».
  testWidgets('a member proposes in his branch: sons, daughters, wives and their names; nothing else', (tester) async {
    tester.view.physicalSize = const Size(430, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    store = memoryStore(persons: t.persons, marriages: t.marriages);
    repo = fakeOf(store)
      ..role = 'member'
      ..queueWrites = true;
    final auth = await signedInAuth(me: {...meFor('member', branchRoot: 205), 'linked_person_id': 205});
    await tester.pumpWidget(NasabApp(auth: auth, store: store));
    await tester.pumpAndSettle();

    // Above his branch (his father): nothing to add.
    openFamilyCard(tester.element(find.byType(Scaffold).first), 152);
    await tester.pumpAndSettle();
    expect(find.text('مشاركة الصورة'), findsOneWidget);
    expect(find.byKey(const Key('family-add-child')), findsNothing);
    expect(find.text('تعديل الأسرة'), findsNothing);
    Navigator.pop(tester.element(find.byType(FamilyCardScreen)));
    await tester.pumpAndSettle();

    // His own family: the card offers it. The page adds and renames, for
    // approval; moving, deleting and what is written about a wife are not his.
    openFamilyCard(tester.element(find.byType(Scaffold).first), 205);
    await tester.pumpAndSettle();
    expect(find.text('تعديل الأسرة'), findsNothing);
    await tester.tap(find.byKey(const Key('family-add-child')));
    await tester.pumpAndSettle();
    expect(find.byType(FamilyEditScreen), findsOneWidget);
    expect(find.text('اقتراح تعديل أسرة عبدالله'), findsOneWidget);
    expect(find.textContaining('يُرسل للإدارة، ويظهر في الشجرة بعد اعتماده'), findsOneWidget);
    expect(find.byTooltip('تعديل الاسم'), findsWidgets);
    expect(find.byTooltip('تعديل اسم الزوجة'), findsWidgets);
    expect(find.byKey(const Key('add-wife')), findsOneWidget);
    expect(find.byTooltip('نقل إلى أم أخرى'), findsNothing);
    expect(find.byTooltip('حذف'), findsNothing);
    expect(find.text('اضغط اسم الزوجة لتظهر معلوماتها.'), findsNothing);
    expect(find.byKey(const Key('assign-mother')), findsNothing);
    expect(find.text('حيّة'), findsNothing);

    await addChild(tester, sectionOf('الزوجة: كاملة يونس فضيل محمود الشوبكي'), 'ابن', 'سالم');
    final c = creates().single;
    expect(c['first_name'], 'سالم');
    expect(c['father_id'], 205);
    expect(c['marriage_id'], 136);
    expect(find.text('تم إرسال الطلب إلى قائمة الاعتماد المركزي.'), findsOneWidget);
    expect(store.genealogy.kidsOf(store.genealogy.byId(205)!).where((k) => k.firstName == 'سالم'), isEmpty,
        reason: 'it shows once the administration approves it');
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

  // Owner, 2026-12-19: the children of أبوفراج (152) were entered with no mother
  // and have branches; when their mothers were added, محمد and الغرياني were typed
  // again under فاطمة. «أغيّر الأصل بكامل فروعه إلى الأم الجديدة».
  group('a child moved to another mother with his whole branch', () {
    const mohamed = 196, gheryani = 199, mrisila = 9159, fatima = 9160, copyM = 9499, copyG = 9500;

    Future<void> openAbuFarraj(WidgetTester tester, {String role = 'super_admin', String? copyBio, bool copyAlive = false}) => open(
      tester,
      152,
      role: role,
      moreMarriages: const [
        Marriage(id: mrisila, husbandId: 152, wifeName: 'مريسيلة', originType: Marriage.outsideLabel, order: 1),
        Marriage(id: fatima, husbandId: 152, wifeName: 'فاطمة', originType: Marriage.outsideLabel, order: 2),
      ],
      morePersons: [
        Person(id: copyM, firstName: 'محمد', fatherId: 152, marriageId: fatima, isAlive: copyAlive, bio: copyBio),
        const Person(id: copyG, firstName: 'الغرياني', fatherId: 152, marriageId: fatima, isAlive: false),
      ],
    );

    List<Map<String, dynamic>> merges() => [for (final w in repo.writes) if (w.containsKey('merge')) w];

    List<int> childrenOf(int marriage) =>
        [for (final p in repo.persons.values) if (p.marriageId == marriage) p.id]..sort();

    /// Everyone under [id]: who they are and whose children.
    Map<int, (int?, int?)> under(int id) => {
      for (final i in store.branchIds(id))
        if (i != id) i: (repo.persons[i]!.fatherId, repo.persons[i]!.marriageId),
    };

    testWidgets('the original moves, one write, and the empty copy folds into him when the user says so', (tester) async {
      await openAbuFarraj(tester);
      final before = under(mohamed);
      expect(before, isNotEmpty);
      // the two can be told apart
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('child-$mohamed')),
          matching: find.textContaining('الذرية: ${before.length}'),
        ),
        findsOneWidget,
      );
      await tapKey(tester, const ValueKey('move-$mohamed'));
      expect(find.textContaining('(${before.length})'), findsOneWidget);
      // nobody is chosen for him: two wives
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'نقل')).onPressed, isNull);
      await tapKey(tester, const ValueKey('mother-$fatima'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(updates().single['update'], mohamed);
      expect(updates().single['fields'], {'marriage_id': fatima});
      expect(merges(), isEmpty, reason: 'asked first');
      await tapKey(tester, const ValueKey('merge-copy-$copyM'));
      expect(merges(), [{'merge': copyM, 'target': mohamed}]);
      expect(childrenOf(fatima), [mohamed, copyG]);
      expect(under(mohamed), before);
      expect(store.genealogy.byId(copyM), isNull);
      expect(updates(), hasLength(1), reason: 'nobody under him is written');
      expect(tester.takeException(), isNull);
    });

    testWidgets('both at once from the children with no mother; the rest stay', (tester) async {
      await openAbuFarraj(tester);
      final others = [for (final k in store.genealogy.childrenOf(152)) if (k.marriageId == null) k.id]
        ..removeWhere({mohamed, gheryani}.contains);
      await tapKey(tester, const Key('assign-mother'));
      await tapKey(tester, const ValueKey('mother-$fatima'));
      for (final id in others) {
        await tapKey(tester, ValueKey('mother-kid-$id'));
      }
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pumpAndSettle();
      await tapKey(tester, const ValueKey('merge-copy-$copyM'));
      await tapKey(tester, const ValueKey('merge-copy-$copyG'));
      expect(childrenOf(fatima), [mohamed, gheryani]);
      expect([for (final id in others) repo.persons[id]!.marriageId], everyElement(isNull));
      expect(merges(), hasLength(2));
    });

    testWidgets('two brothers of one name: «لا» leaves both', (tester) async {
      await openAbuFarraj(tester);
      await tapKey(tester, const ValueKey('move-$gheryani'));
      await tapKey(tester, const ValueKey('mother-$fatima'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لا، شخصان مختلفان'));
      await tester.pumpAndSettle();
      expect(merges(), isEmpty);
      expect(childrenOf(fatima), [gheryani, copyM, copyG]);
    });

    testWidgets('a copy somebody wrote about is never offered for merging', (tester) async {
      await openAbuFarraj(tester, copyBio: 'حافظ للقرآن');
      await tapKey(tester, const ValueKey('move-$mohamed'));
      await tapKey(tester, const ValueKey('mother-$fatima'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(childrenOf(fatima), [mohamed, copyM, copyG]);
    });

    testWidgets('nor one typed alive beside a deceased original', (tester) async {
      await openAbuFarraj(tester, copyAlive: true);
      await tapKey(tester, const ValueKey('move-$mohamed'));
      await tapKey(tester, const ValueKey('mother-$fatima'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(childrenOf(fatima), [mohamed, copyM, copyG]);
    });

    testWidgets('from one wife to the other and back; his own wife is not offered', (tester) async {
      await openAbuFarraj(tester);
      await tapKey(tester, const ValueKey('move-$copyG'));
      expect(find.byKey(const ValueKey('mother-$fatima')), findsNothing);
      // the only other wife is chosen already
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(childrenOf(mrisila), [copyG]);
      await tapKey(tester, const ValueKey('move-$copyG'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(childrenOf(fatima), [copyM, copyG]);
      expect(merges(), isEmpty);
    });

    testWidgets('to a wife added on the way', (tester) async {
      await openAbuFarraj(tester);
      await tapKey(tester, const ValueKey('move-$mohamed'));
      await tapKey(tester, const Key('mother-new'));
      await tester.tap(find.widgetWithText(FilledButton, 'التالي'));
      await tester.pumpAndSettle();
      await fillOutsideWife(tester);
      final m = repo.marriages.values.singleWhere((m) => m.husbandId == 152 && m.wifeName == 'سعاد');
      expect(childrenOf(m.id), [mohamed]);
    });

    testWidgets('a supervisor moves, and is not asked to merge', (tester) async {
      await openAbuFarraj(tester, role: 'branch_supervisor');
      await tapKey(tester, const ValueKey('move-$mohamed'));
      await tapKey(tester, const ValueKey('mother-$fatima'));
      await tester.tap(find.widgetWithText(FilledButton, 'نقل'));
      await tester.pumpAndSettle();
      expect(childrenOf(fatima), contains(mohamed));
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('the last child with no mother: his section goes, the question still comes', (tester) async {
      await open(
        tester,
        306, // يونس, nobody recorded
        moreMarriages: const [Marriage(id: 9161, husbandId: 306, wifeName: 'فاطمة', originType: Marriage.outsideLabel, order: 1)],
        morePersons: const [
          Person(id: 9601, firstName: 'أحمد', fatherId: 306),
          Person(id: 9602, firstName: 'سالم', fatherId: 9601),
          Person(id: 9603, firstName: 'احمد', fatherId: 306, marriageId: 9161),
        ],
      );
      await tapKey(tester, const Key('assign-mother'));
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pumpAndSettle();
      expect(find.text(FamilyCard.unclassifiedTitle), findsNothing);
      await tapKey(tester, const ValueKey('merge-copy-9603'));
      expect(childrenOf(9161), [9601]);
      expect(repo.persons[9602]!.fatherId, 9601);
    });

    testWidgets('a woman\'s page has no such button', (tester) async {
      await open(tester, 29); // فاطمة، زوجة علي
      expect(find.byIcon(Icons.swap_horiz_rounded), findsNothing);
    });

    testWidgets('on a narrow phone the rows and the dialog fit', (tester) async {
      await openAbuFarraj(tester);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await tapKey(tester, const ValueKey('move-$copyM'));
      expect(find.widgetWithText(FilledButton, 'نقل').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('the number of descendants is the number that goes with a deletion', () {
    final t = RealTree.load();
    final s = memoryStore(persons: t.persons, marriages: t.marriages);
    for (final p in t.persons) {
      expect(s.genealogy.descendantCount(p.id), s.branchIds(p.id).length - 1, reason: '${p.id} ${p.firstName}');
    }
  });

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
    await tester.enterText(find.byKey(const Key('name-field')), name);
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

  // Owner, 2026-12-20: «تعديل اسم ابن أو بنت أثناء تعديل الأسرة ولا أضطر لحذف
  // الاسم وكتابته من جديد عند اكتشاف أي خطأ إملائي».
  Future<void> renameChild(WidgetTester tester, int id, String name) async {
    await tapKey(tester, ValueKey('rename-$id'));
    await tester.enterText(find.byKey(const Key('name-field')), name);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
  }

  testWidgets('a son\'s name is corrected in place: the name alone, his branch untouched', (tester) async {
    await open(tester, 152); // أبوفراج
    final branch = store.branchIds(196);
    await tapKey(tester, const ValueKey('rename-196'));
    expect(find.text('تعديل اسم الابن'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('name-field'))).controller!.text, 'محمد');
    await tester.enterText(find.byKey(const Key('name-field')), 'علي');
    await tester.pumpAndSettle();
    expect(find.textContaining('يوجد بين الأبناء «علي»'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('name-field')), '  امحمد ');
    await tester.pumpAndSettle();
    expect(find.textContaining('يوجد بين الأبناء'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(updates(), hasLength(1));
    expect(updates().single['update'], 196);
    expect(updates().single['fields'], {'first_name': 'امحمد'});
    expect(store.branchIds(196), branch);
    expect(find.descendant(of: find.byKey(const ValueKey('child-196')), matching: find.text('امحمد')), findsOneWidget);
    expect(find.byType(FamilyEditScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each icon of the explanation stands beside its own words', (tester) async {
    await open(tester, 152);
    for (final (icon, text) in [
      (Icons.edit_rounded, 'تصحيح الاسم'),
      (Icons.swap_horiz_rounded, 'نقل مع كامل الذرية إلى أم أخرى'),
    ]) {
      final words = tester.getRect(find.text(text));
      final legend = find.descendant(
        of: find.ancestor(of: find.text(text), matching: find.byType(Row)).first,
        matching: find.byIcon(icon),
      );
      expect(tester.getRect(legend).left - words.right, inInclusiveRange(0, 8), reason: text);
    }
  });

  testWidgets('a daughter\'s name is corrected where she is a wife too', (tester) async {
    await open(tester, 152);
    await renameChild(tester, 195, 'خديجه'); // «خديجة», wife of 202
    expect(repo.persons[195]!.firstName, 'خديجه');
    expect(repo.marriages[122]!.wifeName, 'خديجه');
    expect(repo.marriages[122]!.wifeId, 195);
  });

  testWidgets('what follows her name there stays; a name already longer there is left alone', (tester) async {
    await open(tester, 170);
    await renameChild(tester, 174, 'كامله'); // «كاملة يونس فضيل محمود الشوبكي»
    expect(repo.marriages[136]!.wifeName, 'كامله يونس فضيل محمود الشوبكي');
    await tester.pumpWidget(const SizedBox());
    await open(tester, 4);
    await renameChild(tester, 29, 'فاطمة الزهراء'); // «فاطمة الزهراء بنت محمد ﷺ»
    expect(repo.persons[29]!.firstName, 'فاطمة الزهراء');
    expect(repo.marriages[115]!.wifeName, 'فاطمة الزهراء بنت محمد ﷺ');
  });

  testWidgets('an empty name cannot be saved, and the same name writes nothing', (tester) async {
    await open(tester, 152);
    await tapKey(tester, const ValueKey('rename-196'));
    await tester.enterText(find.byKey(const Key('name-field')), '  ');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'حفظ')).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('name-field')), 'محمد');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(repo.writes, isEmpty);
  });

  testWidgets('a supervisor corrects a name; on a woman\'s page it is there too', (tester) async {
    await open(tester, 205, role: 'branch_supervisor');
    await renameChild(tester, 214, 'مبروكه');
    expect(repo.persons[214]!.firstName, 'مبروكه');
    expect(repo.marriages[125]!.wifeName, 'مبروكه بنت عبدالله');
    await tester.pumpWidget(const SizedBox());
    await open(tester, 29); // فاطمة، زوجة علي
    expect(find.byTooltip('تعديل الاسم'), findsWidgets);
    expect(find.byTooltip('نقل إلى أم أخرى'), findsNothing);
  });

  testWidgets('a refused correction says why and changes nothing', (tester) async {
    await open(tester, 152);
    repo.failNextWrite = const ApiException(403, 'هذا السجل مقفل.');
    await renameChild(tester, 195, 'خديجه');
    expect(find.text('هذا السجل مقفل.'), findsOneWidget);
    expect(repo.persons[195]!.firstName, 'خديجة');
    expect(repo.marriages[122]!.wifeName, 'خديجة');
  });

  testWidgets('a woman of the family linked to her record keeps her own name', (tester) async {
    await open(tester, 268); // مرزوقة, linked to her record 294
    final own = store.genealogy.byId(294)!.firstName;
    await rename(tester, 132, 'مرزوقة عبدالرسول');
    expect(repo.marriages[132]!.wifeName, 'مرزوقة عبدالرسول');
    expect(repo.persons[294]!.firstName, own);
  });

  // Owner, 2026-12-23: «اظافة وتعديل اسم ابن … بنت … زوجته او زوجة ثانية».
  testWidgets('what a member adds or corrects goes to the administration, and the tree waits', (tester) async {
    tester.view.physicalSize = const Size(430, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    store = memoryStore(persons: t.persons, marriages: t.marriages);
    repo = fakeOf(store)
      ..role = 'member'
      ..queueWrites = true;
    final auth = await signedInAuth(me: {...meFor('member', branchRoot: 205), 'linked_person_id': 205});
    await tester.pumpWidget(NasabApp(auth: auth, store: store));
    await tester.pumpAndSettle();
    openFamilyEdit(tester.element(find.byType(Scaffold).first), 205);
    await tester.pumpAndSettle();
    final wives = store.genealogy.marriagesOf(205).length;
    final wifeName = repo.marriages[136]!.wifeName;
    final son = store.genealogy.kidsOf(store.genealogy.byId(205)!).firstWhere((k) => k.marriageId == 136);

    await tester.scrollUntilVisible(find.byKey(const Key('add-wife')), 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const Key('add-wife')));
    await tester.pumpAndSettle();
    await fillOutsideWife(tester);
    expect(find.text('تم إرسال الطلب إلى قائمة الاعتماد المركزي.'), findsOneWidget);
    expect(repo.writes.last['propose_wife'], 205);
    expect((repo.writes.last['fields'] as Map)['wife_name'], 'سعاد');
    expect(store.genealogy.marriagesOf(205), hasLength(wives));

    await rename(tester, 136, 'كاملة يونس');
    expect(repo.writes.last, {'propose_marriage': 136, 'fields': {'wife_name': 'كاملة يونس'}, 'version': repo.marriages[136]!.version});
    expect(repo.marriages[136]!.wifeName, wifeName);
    expect(store.genealogy.marriageById(136)!.wifeName, wifeName);

    await renameChild(tester, son.id, 'سليمان');
    expect(repo.writes.last['update'], son.id);
    expect(repo.writes.last['fields'], {'first_name': 'سليمان'});
    expect(find.text('تم إرسال التعديل إلى قائمة الاعتماد المركزي.'), findsOneWidget);
    expect(store.genealogy.byId(son.id)!.firstName, son.firstName);
  });

  // Owner, 2026-12-26: «اجعل الحذف للزوجة الغير مرتبطة بابناء فقط اما اذا ارتبط
  // بها ابناء فلا يتم الحذف».
  testWidgets('a wife with no children can be deleted; one with children cannot', (tester) async {
    await open(tester, 205, moreMarriages: [
      const Marriage(id: 9001, husbandId: 205, wifeName: 'زوجة بالخطأ', originType: Marriage.outsideLabel, order: 9),
    ]);
    final g = store.genealogy;
    for (final m in g.marriagesOf(205).where((m) => g.childrenOfMarriage(m).isNotEmpty)) {
      expect(find.byKey(ValueKey('wife-delete-${m.id}')), findsNothing, reason: m.wifeName);
    }

    await tapKey(tester, const ValueKey('wife-delete-9001'));
    expect(find.text('حذف الزوجة «زوجة بالخطأ»؟'), findsOneWidget);
    expect(find.text('ستُحذف هذه الزوجة من الأسرة نهائياً. لا يمكن التراجع.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('wife-delete-confirm')));
    await tester.pumpAndSettle();
    expect(repo.writes.last, {'delete_marriage': 9001, 'with_record': false});
    expect(store.genealogy.marriageById(9001), isNull);
    expect(find.text('الزوجة: زوجة بالخطأ'), findsNothing);
    expect(find.text('تم حذف الزوجة.'), findsOneWidget);
  });

  testWidgets('a wife whose record is hers alone: the dialog says it goes too, and «إلغاء» keeps her', (tester) async {
    await open(tester, 205, morePersons: [
      const Person(id: 9100, firstName: 'هند', gender: Gender.female, isAlive: false, stage: 5),
    ], moreMarriages: [
      const Marriage(id: 9002, husbandId: 205, wifeName: 'هند', wifeId: 9100, originType: Marriage.outsideLabel, order: 9),
    ]);
    await tapKey(tester, const ValueKey('wife-delete-9002'));
    expect(find.text('ستُحذف هذه الزوجة من الأسرة، ومعها سجلها، نهائياً. لا يمكن التراجع.'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(store.genealogy.marriageById(9002), isNotNull);

    await tapKey(tester, const ValueKey('wife-delete-9002'));
    await tester.tap(find.byKey(const Key('wife-delete-confirm')));
    await tester.pumpAndSettle();
    expect(repo.writes.last, {'delete_marriage': 9002, 'with_record': true});
    expect(store.genealogy.byId(9100), isNull);
  });

  testWidgets('a branch supervisor has no delete for a wife', (tester) async {
    await open(tester, 205, role: 'branch_supervisor', moreMarriages: [
      const Marriage(id: 9001, husbandId: 205, wifeName: 'زوجة بالخطأ', originType: Marriage.outsideLabel, order: 9),
    ]);
    expect(find.byKey(const ValueKey('wife-rename-9001')), findsOneWidget);
    expect(find.byKey(const ValueKey('wife-delete-9001')), findsNothing);
  });
}
