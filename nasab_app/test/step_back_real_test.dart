import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'fixtures/real_tree.dart';

void main() {
  testWidgets('real tree: no «طي محمد» that jumps to برعاص from below', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    final store = memoryStore(
      persons: t.persons,
      marriages: t.marriages,
      events: t.events,
      selectedId: 66,
    );
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();

    Future<void> press(Finder f) async {
      await tester.ensureVisible(f.last);
      await tester.pumpAndSettle();
      await tester.tap(f.last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // On the real tree the chain starts at برعاص, with «صعود» above him.
    expect(find.byKey(const Key('chain-above')), findsOneWidget);
    expect(find.textContaining('الملقب برعاص'), findsNWidgets(2)); // fixed button + banner
    expect(find.text('آدم عليه السلام'), findsNWidgets(2)); // fixed button + jump chip, no ancestor row

    await press(find.byKey(const Key('banner-expand')));
    await press(find.text('حسين'));
    await press(find.text('أمحمد'));
    debugPrint('back bars: ${find.textContaining('رجوع إلى').evaluate().length}'
        ' | fold محمد: ${find.text('طي محمد').evaluate().length}');
    expect(find.textContaining('رجوع إلى'), findsOneWidget);
    expect(find.text('طي محمد'), findsNothing);
  });
}
