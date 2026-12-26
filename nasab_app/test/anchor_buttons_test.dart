import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/tree_screen.dart';
import 'package:nasab_app/state/ui_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers.dart';
import 'fixtures/real_tree.dart';

void main() {
  testWidgets('three fixed buttons start the chain at كعب / النبي ﷺ / برعاص, whoever is selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    // Someone far from برعاص's line is selected (the last person of the file).
    final other = t.persons.last.id;
    final store = memoryStore(
      persons: t.persons,
      marriages: t.marriages,
      events: t.events,
      selectedId: other,
    );
    final app = await testApp(store);
    TreeScreen.defaultAnchor = 'prophet'; // the real default
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();

    // The buttons are always the same three.
    expect(find.byKey(const Key('anchor-adam')), findsNothing);
    expect(find.byKey(const Key('anchor-kaab')), findsOneWidget);
    expect(find.byKey(const Key('anchor-prophet')), findsOneWidget);
    expect(find.byKey(const Key('anchor-baras')), findsOneWidget);
    expect(find.text('آدم عليه السلام'), findsNothing);

    // Opens at النبي ﷺ (default), not at the selected person.
    expect(find.textContaining('صعود: أجداد محمد ﷺ'), findsOneWidget);
    expect(find.text('نسخ النسب'), findsNothing);
    expect(find.text('نسخ مرقّمًا'), findsNothing);

    // كعب: the first name of the page, with nobody above him to go up to.
    await tester.tap(find.byKey(const Key('anchor-kaab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chain-above')), findsNothing);

    // النبي ﷺ: the page starts at him.
    await tester.tap(find.byKey(const Key('anchor-prophet')));
    await tester.pumpAndSettle();
    expect(find.textContaining('صعود: أجداد محمد ﷺ'), findsOneWidget);

    // Back to برعاص, and up from him shows the ancestors.
    await tester.tap(find.byKey(const Key('anchor-baras')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chain-above')));
    await tester.tap(find.byKey(const Key('chain-above')));
    await tester.pumpAndSettle();
    expect(find.text('طي ما فوق برعاص'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«صعود» and «النسب» begin at كعب; a line that never reaches him stays whole', (tester) async {
    tester.view.physicalSize = const Size(430, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    final store = memoryStore(persons: t.persons, marriages: t.marriages, events: t.events, selectedId: 66);
    final app = await testApp(store);
    TreeScreen.defaultAnchor = 'prophet'; // the real default
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();

    // Up from the Prophet ﷺ: his eight ancestors down from كعب, and no one above.
    expect(find.text('صعود: أجداد محمد ﷺ حتى كعب (8 أسماء)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chain-above')));
    await tester.pumpAndSettle();
    expect(find.text('سلسلة النسب من كعب إلى محمد ﷺ'), findsOneWidget);
    for (final name in ['كعب', 'مرة', 'حكيم', 'قصي', 'عبد مناف', 'هاشم', 'عبدالمطلب', 'عبدالله']) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    expect(find.text('لؤي'), findsNothing);
    expect(find.text('آدم'), findsNothing);

    // كعب himself: nobody to go up to, and the page is his descendants.
    await tester.tap(find.byKey(const Key('anchor-kaab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chain-above')), findsNothing);
    expect(find.text('ذرية كعب'), findsOneWidget);

    // He has a banner like the other two; pressing it opens his son under him.
    expect(find.byKey(const Key('banner-expand')), findsOneWidget);
    expect(find.text('مرة'), findsNothing);
    await tester.tap(find.text('كعب').last);
    await tester.pumpAndSettle();
    expect(find.text('مرة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('banner-expand')));
    await tester.pumpAndSettle();
    expect(find.text('مرة'), findsNothing);

    // «النسب» of برعاص.
    await tester.tap(find.text('النسب'));
    await tester.pumpAndSettle();
    final line = store.genealogy.ancestorsOf(66);
    final links = line.indexWhere((p) => p.id == store.genealogy.kaab!.id) + 1;
    expect(find.text('عمود النسب من كعب إلى المحدد'), findsOneWidget);
    expect(find.text('$links حلقات'), findsOneWidget);
    expect(find.text('لؤي'), findsNothing);
    expect(find.text('آدم'), findsNothing);

    // عثمان بن عفان's recorded line does not reach كعب: nothing of it is hidden.
    final othman = t.persons.firstWhere((p) => p.firstName == 'عثمان' && store.genealogy.byId(p.fatherId)?.firstName == 'عفان');
    store.select(othman.id);
    await tester.pumpAndSettle();
    expect(find.text('عمود النسب من الجذر الأعلى إلى المحدد'), findsOneWidget);
    expect(find.text('أبو العاص'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('only the line above كعب is left out of «الفروع» and the written nasab', () {
    final t = RealTree.load();
    final g = Genealogy(t.persons, t.marriages);
    final above = g.ancestorsOf(g.kaab!.id).skip(1).map((p) => p.id).toSet();
    expect(above, hasLength(41));

    final shown = <int>{};
    final stack = [...g.shownRoots];
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      if (shown.add(p.id)) stack.addAll(g.childrenOf(p.id));
    }
    expect(shown, t.persons.map((p) => p.id).toSet().difference(above));
    expect(g.shownRoots.first.id, g.kaab!.id, reason: 'كعب is the first row of the page');

    // Generations count from him, not from آدم.
    expect(g.generationDepth(g.kaab!.id), 0);
    expect(g.generationDepth(66), 28);
    expect(g.maxDepth, 42);

    for (final p in t.persons.where((p) => !above.contains(p.id))) {
      final lines = g.numberedNasab(p).split('\n');
      final line = g.lineFromRoot(p);
      expect(line.map((x) => x.id).toSet().intersection(above), isEmpty, reason: p.firstName);
      expect(line.last.id, p.id);
      expect(lines, hasLength(line.length));
    }
    final baras = g.numberedNasab(g.byId(66)!).split('\n');
    expect(baras.first, '1- كعب');
    expect(baras.last, '${baras.length}- محمد برعاص');
    expect(baras, contains('9- محمد ﷺ'));
  });

  testWidgets('«الفروع» and the person card name no one above كعب', (tester) async {
    tester.view.physicalSize = const Size(430, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    await tester.pumpWidget(
      await testApp(memoryStore(persons: t.persons, marriages: t.marriages, events: t.events, selectedId: 66)),
    );
    await tester.pumpAndSettle();
    // The home page counts the generations from كعب.
    expect(find.descendant(of: find.ancestor(of: find.text('جيل في العمود'), matching: find.byType(Column)).first, matching: find.text('43')), findsOneWidget);
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الفروع'));
    await tester.pumpAndSettle();
    // It stands on برعاص's families: كعب is only the fixed button.
    expect(find.text('كعب'), findsOneWidget);
    expect(find.text('لؤي'), findsNothing);
    expect(find.text('آدم'), findsNothing);

    final kaab = Genealogy(t.persons, t.marriages).kaab!;
    openPerson(
      tester.element(find.byType(TreeScreen)),
      t.persons.firstWhere((p) => p.firstName == 'مرة' && p.fatherId == kaab.id).id,
    );
    await tester.pumpAndSettle();
    expect(find.text('مرة كعب'), findsOneWidget); // «سلسلة النسب» on his card
    expect(find.text('1 من كعب'), findsOneWidget); // «الجيل»
    expect(find.textContaining('لؤي'), findsNothing);
    String? clip;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.text('نسخ النسب مرقّمًا'));
    await tester.pumpAndSettle();
    expect(clip, '1- كعب\n2- مرة');
    expect(find.text('تم نسخ النسب مرقّمًا إلى كعب.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone left on the old button of آدم opens at محمد ﷺ, at the top of the page', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'nasab_ui_v1': '{"tab":1,"treeAnchor":"adam","treeScroll":900.0}',
    });
    UiMemory.init(await SharedPreferences.getInstance());
    addTearDown(UiMemory.reset);
    final t = RealTree.load();
    final app = await testApp(memoryStore(persons: t.persons, marriages: t.marriages, events: t.events));
    TreeScreen.defaultAnchor = 'prophet'; // the real default
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    if (find.byKey(const Key('anchor-prophet')).evaluate().isEmpty) {
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('صعود: أجداد محمد ﷺ').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('anchor-adam')), findsNothing);
    expect(UiMemory.getString('treeAnchor'), 'prophet');
  });
}
