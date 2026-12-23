import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/family_edit_screen.dart';
import 'package:nasab_app/screens/person_form_screen.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

Future<void> openForm(WidgetTester tester, {Person? editing, int? fatherId}) async {
  final ctx = tester.element(find.byType(Scaffold).first);
  Navigator.push(ctx, MaterialPageRoute(builder: (_) => PersonFormScreen(editing: editing, fatherId: fatherId)));
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  final button = find.byWidgetPredicate((w) => w is FilledButton);
  await tester.ensureVisible(button.last);
  await tester.tap(button.last);
  await tester.pumpAndSettle();
}

void main() {
  const big = Size(430, 1900);

  testWidgets('a server 422 shows under the matching field', (tester) async {
    final repo = FakeFamilyRepository()
      ..failNextWrite = const ApiException(422, 'السنة في المستقبل', fieldErrors: {
        'birth_year': ['السنة في المستقبل'],
      });
    await pumpApp(tester, repo: repo, size: big);
    await openForm(tester, fatherId: 7);

    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *'), 'يوسف');
    await save(tester);

    expect(find.byType(PersonFormScreen), findsOneWidget, reason: 'form stays open');
    expect(find.text('السنة في المستقبل'), findsWidgets);
  });

  testWidgets('a queued (202) addition pops with the server message', (tester) async {
    final repo = FakeFamilyRepository()..queueWrites = true;
    final store = await pumpApp(tester, role: 'member', repo: repo, size: big);
    await openForm(tester, fatherId: 7);

    expect(find.text('إرسال للمراجعة المركزية'), findsOneWidget);
    expect(find.text('البطن / الزواج'), findsOneWidget, reason: 'a new child still has his mother chosen');
    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *'), 'يوسف');
    await save(tester);

    expect(find.byType(PersonFormScreen), findsNothing);
    expect(find.text('تم إرسال الطلب إلى قائمة الاعتماد المركزي.'), findsOneWidget);
    expect(store.persons.length, 10);
  });

  // Owner, 2026-12-23: «اقتراح تعديل» opens the dates, places and documentation
  // and the family, and leaves moving him in the tree to the administration.
  testWidgets("a member's «اقتراح تعديل» keeps the person in place and opens his family", (tester) async {
    final repo = FakeFamilyRepository()..queueWrites = true;
    await pumpApp(tester, role: 'member', repo: repo, size: big);
    await openForm(tester, editing: await repo.person(6));

    for (final gone in ['الأب في السلسلة', 'المرحلة', 'البطن / الزواج']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    for (final open in ['الاسم الأول الرسمي *', 'على قيد الحياة', 'التواريخ والأماكن', 'مكان الميلاد', 'التوثيق', 'مصدر التوثيق']) {
      expect(find.text(open), findsOneWidget, reason: open);
    }
    await tester.enterText(find.widgetWithText(TextFormField, 'مكان الميلاد'), 'شحات');
    await tester.enterText(find.widgetWithText(TextFormField, 'مصدر التوثيق'), 'شهادة ميلاد');
    await save(tester);
    expect(find.text('تم إرسال التعديل إلى قائمة الاعتماد المركزي.'), findsOneWidget);
    expect(repo.writes.single['fields'], {'birth_place': 'شحات', 'verification_source': 'شهادة ميلاد'});

    await openForm(tester, editing: await repo.person(6));
    await tester.ensureVisible(find.byKey(const Key('form-family')));
    await tester.tap(find.byKey(const Key('form-family')));
    await tester.pumpAndSettle();
    expect(find.byType(FamilyEditScreen), findsOneWidget);
    expect(find.byKey(const Key('add-wife')), findsOneWidget);
  });

  testWidgets('a direct writer still moves a person in the tree from his form', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: big);
    await openForm(tester, editing: await repo.person(6));
    expect(find.text('الأب في السلسلة'), findsOneWidget);
    expect(find.text('البطن / الزواج'), findsOneWidget);
    expect(find.byKey(const Key('form-family')), findsNothing);
  });

  testWidgets('a 409 opens the conflict dialog', (tester) async {
    final repo = FakeFamilyRepository()
      ..failNextWrite = const ApiException(409, 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.');
    await pumpApp(tester, repo: repo, size: big);
    final person = await repo.person(9);
    await openForm(tester, editing: person);

    await tester.enterText(find.widgetWithText(TextFormField, 'نبذة'), 'جديد');
    await save(tester);

    expect(find.text('تعارض في التعديل'), findsOneWidget);
    await tester.tap(find.text('تحديث'));
    await tester.pumpAndSettle();
    expect(find.text('تم تحديث السجل، راجع التعديلات ثم احفظ.'), findsOneWidget);
  });

  testWidgets('edits send only changed fields with the version, never masked ones', (tester) async {
    final repo = FakeFamilyRepository()..maskedOnCard = const ['phone'];
    await pumpApp(tester, repo: repo, size: big);
    final person = await repo.person(6);
    await openForm(tester, editing: person);

    await tester.enterText(find.widgetWithText(TextFormField, 'نبذة'), 'نبذة جديدة');
    await save(tester);

    final w = repo.writes.single;
    expect(w['update'], 6);
    expect(w['version'], 1);
    expect(w['fields'], {'bio': 'نبذة جديدة'});
  });

  testWidgets('members cannot add a new batn', (tester) async {
    await pumpApp(tester, role: 'member', size: big);
    await openForm(tester, fatherId: 3);
    expect(find.byTooltip('بطن جديد'), findsNothing);
  });

  // Final review #5: reloading after a conflict must not revert the other edit.
  testWidgets("after a conflict reload, only the user's own edits are sent", (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1900));
    final person = await repo.person(9);
    await openForm(tester, editing: person);

    // Someone else changes the residence meanwhile.
    repo.serverEdit(repo.persons[9]!.copyWith(currentPlace: 'مصراتة', version: 2));
    repo.failNextWrite = const ApiException(409, 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.');

    await tester.enterText(find.widgetWithText(TextFormField, 'نبذة'), 'نبذة خالد');
    await save(tester);
    await tester.tap(find.text('تحديث'));
    await tester.pumpAndSettle();
    await save(tester);

    final w = repo.writes.last;
    expect(w['version'], 2);
    expect(w['fields'], {'bio': 'نبذة خالد'});
    expect(repo.persons[9]!.currentPlace, 'مصراتة');
  });

  // Found on the emulator: closing the new-batn dialog crashed (controller
  // disposed during the closing animation).
  testWidgets('adding a new batn from the form works and selects it', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1900));
    await openForm(tester, fatherId: 7);

    await tester.tap(find.byTooltip('بطن جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'اسم الزوجة أو الأسرة'), 'أسرة جديدة');
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repo.marriages.values.where((m) => m.wifeName == 'أسرة جديدة'), hasLength(1));
    expect(find.text('أسرة جديدة'), findsOneWidget, reason: 'new batn is selected in the dropdown');
  });

  testWidgets('a mother from outside the family: her four-part name and tribe go with her batn', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1900));
    await openForm(tester, fatherId: 7);
    await tester.tap(find.byTooltip('بطن جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'اسم الزوجة أو الأسرة'), 'سعاد');
    await tester.tap(find.text('من خارجها'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wife-full-name')), 'سعاد علي حسن سالم');
    await tester.enterText(find.byKey(const Key('wife-tribe')), 'العواقير');
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      repo.marriages.values.singleWhere((m) => m.wifeName == 'سعاد').wifeInfo,
      'الاسم الرباعي: سعاد علي حسن سالم\nالقبيلة: العواقير',
    );
  });
}
