import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  testWidgets('the page rises to the end of the branches that open', (
    tester,
  ) async {
    // A short phone screen: the names opened below used to fall off the bottom.
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(int id, String name, int? father, {String? nick}) =>
        Person(id: id, firstName: name, fatherId: father, nickname: nick);
    final store = memoryStore(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'مسعود', 2),
        p(5, 'أمحمد', 3),
        p(6, 'علي', 5),
        for (var i = 0; i < 8; i++) p(10 + i, 'ابن$i', 6),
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
    await press(find.text('أمحمد'));
    await press(find.text('علي'));
    await tester.pumpAndSettle();
    // علي's eight sons opened under him: the page rose to their END, so the last
    // son and the «رجوع» button are both on screen.
    final back = tester.getBottomLeft(find.byKey(const Key('step-back-2'))).dy;
    expect(back, lessThanOrEqualTo(900));
    expect(back, greaterThan(0));
    final last = tester.getTopLeft(find.text('ابن7').last).dy;
    expect(last, inInclusiveRange(0, back));
    expect(tester.takeException(), isNull);
  });
}
