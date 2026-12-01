import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'helpers.dart';
import 'fixtures/real_tree.dart';

void main() {
  testWidgets('the chart stands on محمد الملقب برعاص, whoever is selected; a tap moves it and the button brings it back', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RealTree.load();
    final g = Genealogy(t.persons, t.marriages);
    final baras = t.persons.firstWhere((p) => p.nickname == 'برعاص');
    final father = g.byId(baras.fatherId)!;
    // Someone far from برعاص is selected (the last person of the file).
    final store = memoryStore(
      persons: t.persons,
      marriages: t.marriages,
      events: t.events,
      selectedId: t.persons.last.id,
    );
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المخطط'));
    await tester.pumpAndSettle();

    // The chart is برعاص's: his father is on it, and there is no way-back button yet.
    expect(find.byKey(const Key('chart-back-baras')), findsNothing);
    expect(find.text(g.nameOf(father)), findsWidgets);

    // A tap on a name centres the chart on him; the button returns to برعاص.
    await tester.ensureVisible(find.text(g.nameOf(father)).first);
    await tester.tap(find.text(g.nameOf(father)).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-back-baras')), findsOneWidget);
    expect(store.selected!.id, t.persons.last.id); // the app's selection is untouched

    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('chart-back-baras'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chart-back-baras')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-back-baras')), findsNothing);

    // Leaving the chart and coming back starts at برعاص again.
    await tester.tap(find.text('السلسلة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المخطط'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-back-baras')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
