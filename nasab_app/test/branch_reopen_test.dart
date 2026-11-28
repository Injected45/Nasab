import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/ui_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(UiMemory.reset);

  testWidgets('pressing a father again shows all his sons, level by level', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    UiMemory.init(await SharedPreferences.getInstance());
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(int id, String name, int? father, {String? nick}) =>
        Person(id: id, firstName: name, fatherId: father, nickname: nick);
    final store = FamilyStore.memory(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'مسعود', 2),
        p(5, 'الشوبكي', 3),
        p(6, 'محمد', 5),
        p(7, 'محمود', 5),
        p(8, 'عائشة', 5),
        p(9, 'عبدالله', 6),
        p(10, 'علي', 6),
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
    await press(find.text('حسين'));
    await press(find.text('الشوبكي'));
    // all three sons of الشوبكي are there
    expect(find.text('محمود'), findsOneWidget);
    expect(find.text('عائشة'), findsOneWidget);
    await press(find.text('محمد'));
    // محمد opened: his brothers are hidden, his sons shown
    expect(find.text('عائشة'), findsNothing);
    expect(find.text('عبدالله'), findsOneWidget);

    // back up: pressing الشوبكي closes everything under him
    await press(find.text('الشوبكي'));
    expect(find.text('عبدالله'), findsNothing);
    // down again, one level at a time: الشوبكي shows ALL his sons, not the old spot
    await press(find.text('الشوبكي'));
    expect(find.text('محمود'), findsOneWidget);
    expect(find.text('عائشة'), findsOneWidget);
    expect(find.text('عبدالله'), findsNothing);
    await press(find.text('محمد').last);
    expect(find.text('عبدالله'), findsOneWidget);
    expect(find.text('علي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
