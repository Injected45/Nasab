import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';

void main() {
  testWidgets('a mother from the same family is linked both ways', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Person p(
      int id,
      String name,
      int? father, {
      String? nick,
      Gender g = Gender.male,
      int? marriage,
    }) => Person(
      id: id,
      firstName: name,
      fatherId: father,
      nickname: nick,
      gender: g,
      marriageId: marriage,
    );
    final store = FamilyStore.memory(
      persons: [
        p(1, 'آدم', null),
        p(2, 'محمد', 1, nick: 'برعاص'),
        p(3, 'حسين', 2),
        p(4, 'عبدالجواد', 3),
        p(5, 'مريم', 4, g: Gender.female),
        p(6, 'محمد', 3), // her husband, a son of حسين
        p(7, 'عبدالله', 6, marriage: 50), // their son, by marriage 50
      ],
      marriages: const [
        Marriage(
          id: 50,
          husbandId: 6,
          wifeName: 'مريم بنت عبدالجواد',
          originType: 'داخل العائلة/القبيلة',
          wifeId: 5,
        ),
      ],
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
    // her side: مريم, under her father, is shown as the wife of her husband
    await press(find.text('عبدالجواد'));
    expect(find.text('زوجة محمد بن حسين'), findsOneWidget);
    // pressing her opens her son, who points back to her
    await press(find.text('مريم'));
    expect(find.text('عبدالله'), findsOneWidget);
    expect(find.text('أمه مريم بنت عبدالجواد'), findsOneWidget);
    // the father's side shows the same son with the same link
    await press(find.text('عبدالجواد')); // close
    await press(find.text('محمد').last);
    expect(find.text('عبدالله'), findsOneWidget);
    expect(find.text('أمه مريم بنت عبدالجواد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
