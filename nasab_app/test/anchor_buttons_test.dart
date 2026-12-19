import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

    // كعب: the page starts at him, with his ancestors folded and his son under him.
    await tester.tap(find.byKey(const Key('anchor-kaab')));
    await tester.pumpAndSettle();
    expect(find.textContaining('صعود: أجداد كعب'), findsOneWidget);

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
