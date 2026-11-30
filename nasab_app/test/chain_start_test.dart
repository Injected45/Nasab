import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  testWidgets('the chain opens at برعاص; «صعود» shows his ancestors, «طي» hides them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(int id, String name, int? father, {String? nick}) =>
        Person(id: id, firstName: name, fatherId: father, nickname: nick);
    final store = memoryStore(
      persons: [
        p(1, 'آدم', null),
        p(2, 'جد', 1),
        p(3, 'محمد', 2), // the Prophet
        p(4, 'فاطمة', 3),
        p(5, 'محمد', 4, nick: 'برعاص'),
        p(6, 'حسين', 5),
        p(7, 'مسعود', 5),
      ],
      marriages: const [],
      events: const [],
      selectedId: 5,
    );
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();

    // First on the page: برعاص. His ancestors are not drawn yet.
    expect(find.textContaining('الملقب برعاص'), findsNWidgets(2)); // fixed button + banner
    expect(find.text('جد'), findsNothing);
    expect(find.byKey(const Key('chain-above')), findsOneWidget);

    // Up: the ancestors appear above him.
    await tester.ensureVisible(find.byKey(const Key('chain-above')));
    await tester.tap(find.byKey(const Key('chain-above')));
    await tester.pumpAndSettle();
    expect(find.text('جد'), findsOneWidget);
    expect(find.text('طي ما فوق برعاص'), findsOneWidget);

    // Fold them again: back to starting at برعاص.
    await tester.tap(find.byKey(const Key('chain-above')));
    await tester.pumpAndSettle();
    expect(find.text('جد'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
