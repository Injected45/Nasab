import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';

void main() {
  testWidgets('Bar\'as branches open level by level without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(
      int id,
      String name,
      int? father, {
      String? nick,
      Gender g = Gender.male,
    }) => Person(
      id: id,
      firstName: name,
      fatherId: father,
      nickname: nick,
      gender: g,
    );
    final store = FamilyStore.memory(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'مسعود', 2),
        p(5, 'عبدالمولى', 2),
        p(6, 'مخلب', 2),
        p(7, 'عبدالمولى', 3),
        p(8, 'الشوبكي', 7),
        p(9, 'محمد', 8),
        p(10, 'عبدالله', 9),
        p(11, 'الحسن', 10),
        p(12, 'محمد', 10),
        p(13, 'محمد', 11),
        p(14, 'فاطمة بوشترت', 13, g: Gender.female),
      ],
      marriages: const [],
      events: const [],
      selectedId: 2,
    );
    await tester.pumpWidget(NasabApp(store: store));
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
    expect(find.text('مسعود'), findsOneWidget);
    await press(find.text('حسين'));
    expect(find.text('مسعود'), findsNothing); // brothers hidden
    await press(find.text('عبدالمولى'));
    await press(find.text('الشوبكي'));
    await press(find.text('محمد').last);
    await press(find.text('عبدالله'));
    await press(find.text('الحسن'));
    await press(find.text('محمد').last);
    expect(find.text('فاطمة بوشترت'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
