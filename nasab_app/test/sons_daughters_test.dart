import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  testWidgets('sons come first, daughters after, each under its own heading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(int id, String name, int? father, {String? nick, Gender? g}) =>
        Person(
          id: id,
          firstName: name,
          fatherId: father,
          nickname: nick,
          gender: g ?? Gender.male,
        );
    final store = memoryStore(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'مسعود', 2),
        // the daughter is entered BETWEEN the sons
        p(5, 'سالم', 3),
        p(6, 'سلمى', 3, g: Gender.female),
        p(7, 'ناجي', 3),
      ],
      marriages: const [],
      events: const [],
      selectedId: 2,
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

    await press(find.byKey(const Key('banner-expand')));
    await press(find.text('حسين'));
    expect(find.text('الأبناء'), findsOneWidget);
    expect(find.text('البنات'), findsOneWidget);
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('سالم'), lessThan(y('ناجي')));
    expect(y('ناجي'), lessThan(y('البنات'))); // both sons above the daughters' heading
    expect(y('البنات'), lessThan(y('سلمى')));
    expect(tester.takeException(), isNull);
  });
}
