import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/screens/tree_screen.dart';
import 'helpers.dart';
import 'fixtures/real_tree.dart';

void main() {
  testWidgets('three fixed buttons start the chain at آدم / النبي ﷺ / برعاص, whoever is selected', (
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
    TreeScreen.defaultAnchor = 'adam'; // the real default
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();

    // The buttons are always the same three.
    expect(find.byKey(const Key('anchor-adam')), findsOneWidget);
    expect(find.byKey(const Key('anchor-kaab')), findsOneWidget);
    expect(find.byKey(const Key('anchor-prophet')), findsOneWidget);
    expect(find.byKey(const Key('anchor-baras')), findsOneWidget);
    expect(find.text('آدم عليه السلام'), findsWidgets);

    // Opens at آدم (default), not at the selected person: nothing above him.
    expect(find.byKey(const Key('chain-above')), findsNothing);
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

    // آدم: he is the first name, nothing above him to go up to.
    await tester.tap(find.byKey(const Key('anchor-adam')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chain-above')), findsNothing);

    // Back to برعاص, and up from him shows the ancestors.
    await tester.tap(find.byKey(const Key('anchor-baras')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chain-above')));
    await tester.tap(find.byKey(const Key('chain-above')));
    await tester.pumpAndSettle();
    expect(find.text('طي ما فوق برعاص'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
