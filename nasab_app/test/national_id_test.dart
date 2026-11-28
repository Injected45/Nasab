import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

import 'fixtures/sample_data.dart';

void main() {
  test('the national number survives copy and JSON', () {
    const p = Person(id: 1, firstName: 'محمد', nationalId: '119900123456');
    expect(Person.fromJson(p.toJson()).nationalId, '119900123456');
    expect(p.copyWith(firstName: 'علي').nationalId, '119900123456');
    expect(p.copyWith(nationalId: null).nationalId, isNull);
    expect(
      Person.fromJson(const Person(id: 2, firstName: 'x').toJson()).nationalId,
      isNull,
    );
  });

  testWidgets(
    'add-person form has an optional national number, digits only, saved on the person',
    (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = memoryStore(
        persons: samplePersons,
        marriages: sampleMarriages,
        events: sampleEvents,
        selectedId: 7,
      );
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('إضافة فرد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة فرد'));
      await tester.pumpAndSettle();

      final nameField = find.widgetWithText(
        TextFormField,
        'الاسم الأول الرسمي *',
      );
      final idField = find.widgetWithText(
        TextFormField,
        'الرقم الوطني (بيانات حساسة)',
      );
      await tester.enterText(nameField, 'يوسف');
      await tester.ensureVisible(idField);
      await tester.pumpAndSettle();

      // letters are refused
      await tester.enterText(idField, 'ab12');
      await tester.tap(find.text('حفظ مباشرة في الشجرة'));
      await tester.pumpAndSettle();
      expect(store.persons.length, 10);

      // empty is fine (optional); digits are saved
      await tester.enterText(idField, '119900123456');
      await tester.tap(find.text('حفظ مباشرة في الشجرة'));
      await tester.pumpAndSettle();
      expect(store.persons.length, 11);
      expect(store.selected!.firstName, 'يوسف');
      // The number is saved on the server's record. The tree rows the app
      // keeps never carry it (only the person card does), so it is read there.
      expect(fakeOf(store).persons[store.selected!.id]!.nationalId, '119900123456');
      expect(store.selected!.nationalId, isNull);
      expect((await fakeOf(store).person(store.selected!.id)).nationalId, '119900123456');
    },
  );

  testWidgets(
    'the card shows the national number and hides it from ordinary members',
    (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final persons = [
        for (final p in samplePersons)
          p.id == 7 ? p.copyWith(nationalId: '119900123456') : p,
      ];
      final store = memoryStore(
        persons: persons,
        marriages: sampleMarriages,
        events: sampleEvents,
        selectedId: 7,
      );
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('البطاقة'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('الرقم الوطني'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('119900123456'), findsOneWidget);

      // Masking comes from the server: a member's card arrives without it.
      fakeOf(store).maskedOnCard = const ['national_id'];
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('البطاقة'));
      await tester.pumpAndSettle();
      expect(find.text('119900123456'), findsNothing);
    },
  );
}
