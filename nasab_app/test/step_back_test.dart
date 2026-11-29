import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  testWidgets('folding goes back one stage at a time, in the order opened', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(int id, String name, int? father, {String? nick}) =>
        Person(id: id, firstName: name, fatherId: father, nickname: nick);
    // برعاص ← حسين ← أمحمد ← علي ← {سالم، ناجي}
    final store = memoryStore(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'مسعود', 2),
        p(5, 'أمحمد', 3),
        p(6, 'علي', 5),
        p(7, 'سالم', 6),
        p(8, 'ناجي', 6),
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
    expect(find.text('سالم'), findsOneWidget);

    // The fold button is named after the name BEFORE the one you are on
    // (علي's sons are showing → «أمحمد»), never after برعاص.
    expect(find.text('رجوع إلى أمحمد'), findsOneWidget);
    expect(find.text('طي محمد'), findsNothing);
    await press(find.byKey(const Key('step-back-2')));
    expect(find.text('سالم'), findsNothing);
    expect(find.text('علي'), findsWidgets);

    // Now أمحمد's sons show → the button names حسين.
    expect(find.text('رجوع إلى حسين'), findsOneWidget);
    // The top plate also folds one stage, not the whole branch.
    await press(find.text('حسين'));
    expect(find.text('علي'), findsNothing);
    expect(find.text('أمحمد'), findsWidgets);
    expect(find.text('مسعود'), findsNothing); // حسين is still the chosen branch

    // Only حسين's sons left: the button names محمد and brings the brothers back.
    expect(find.text('رجوع إلى محمد'), findsOneWidget);
    await press(find.byKey(const Key('step-back-2')));
    expect(find.text('مسعود'), findsWidgets);
    expect(find.text('طي محمد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
