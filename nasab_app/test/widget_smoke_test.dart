import 'fixtures/sample_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await testApp(memoryStore(
          persons: samplePersons,
          marriages: sampleMarriages,
          events: sampleEvents,
          selectedId: 7,
        )),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('app boots and every tab renders', (tester) async {
    await pumpApp(tester);
    expect(find.text('نسب برعاص'), findsWidgets);
    expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget);

    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    // The full chain (trunk) is the default tree view.
    expect(find.textContaining('اسمًا في سلسلة واحدة'), findsOneWidget);

    await tester.tap(find.text('المخطط'));
    await tester.pumpAndSettle();
    expect(
      find.text('اضغط على أي اسم لعرض مخططه، واضغط مطولاً لفتح بطاقته.'),
      findsOneWidget,
    );

    await tester.tap(find.text('النسب'));
    await tester.pumpAndSettle();
    expect(find.text('عمود النسب من الجذر الأعلى إلى المحدد'), findsOneWidget);

    await tester.tap(find.text('البطون'));
    await tester.pumpAndSettle();
    expect(find.textContaining('حسب البطون'), findsOneWidget);

    await tester.tap(find.text('الفروع'));
    await tester.pumpAndSettle();
    expect(find.text('الشجرة الكاملة للفروع'), findsOneWidget);

    await tester.tap(find.text('القرابة'));
    await tester.pumpAndSettle();
    expect(find.text('أقرب جد مشترك'), findsOneWidget);

    await tester.tap(find.text('الإدارة'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('أداة دمج السجلات المكررة'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('أداة دمج السجلات المكررة'), findsOneWidget);
  });

  testWidgets(
    'back arrow: tree sub-view -> chart -> home; pushed screens pop',
    (tester) async {
      await pumpApp(tester);
      expect(
        find.byIcon(Icons.arrow_back_rounded),
        findsNothing,
      ); // home has none
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('البطون'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('اسمًا في سلسلة واحدة'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget);

      // the phone's back button behaves the same as the arrow
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('البطون'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('اسمًا في سلسلة واحدة'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget);

      // a pushed screen has its own back arrow
      await tester.ensureVisible(find.text('إضافة فرد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة فرد'));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget);
    },
  );

  testWidgets('tapping a name opens its branches and keeps the chain', (
    tester,
  ) async {
    final store = memoryStore(
      persons: samplePersons,
      marriages: sampleMarriages,
      events: sampleEvents,
      selectedId: 7,
    );
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    expect(find.text('مختار'), findsNothing);
    await tester.ensureVisible(find.text('برعاص'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('برعاص'));
    await tester.pumpAndSettle();
    expect(find.text('مختار'), findsOneWidget);
    // the brothers show together; the chain's own link is among them as a plain name
    expect(find.text('سالم'), findsNWidgets(2));
    expect(store.selected!.id, 7); // the chain was not cut
    expect(find.textContaining('اسمًا في سلسلة واحدة'), findsOneWidget);
    await tester.tap(find.text('برعاص'));
    await tester.pumpAndSettle();
    expect(find.text('مختار'), findsNothing);
  });

  testWidgets('the Prophet opens into four branches like the printed chart', (
    tester,
  ) async {
    const bio =
        'جده لأمه: وهب بن عبد مناف، وجدته لأمه: برة بنت عبدالعزى.\nإخوته من الرضاعة: من حليمة السعدية: عبدالله وأنيسة وحذافة (الشيماء)؛ ومن ثويبة: حمزة بن عبدالمطلب، وأبو سلمة عبدالله بن عبدالأسد.';
    final store = memoryStore(
      persons: const [
        Person(id: 1, firstName: 'عبدالمطلب'),
        Person(id: 2, firstName: 'عبدالله', fatherId: 1),
        Person(id: 3, firstName: 'محمد', fatherId: 2, marriageId: 10, bio: bio),
        Person(id: 4, firstName: 'القاسم', fatherId: 3, marriageId: 11),
      ],
      marriages: const [
        Marriage(
          id: 10,
          husbandId: 2,
          wifeName: 'آمنة بنت وهب بن عبد مناف',
          originType: 'x',
        ),
        Marriage(
          id: 11,
          husbandId: 3,
          wifeName: 'خديجة بنت خويلد',
          originType: 'x',
        ),
      ],
      events: const [],
      selectedId: 3,
    );
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('banner-expand')));
    await tester.tap(find.byKey(const Key('banner-expand')));
    await tester.pumpAndSettle();
    for (final t in ['أولاده', 'زوجاته', 'أجداده', 'إخوته من الرضاعة']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.ensureVisible(find.text('إخوته من الرضاعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إخوته من الرضاعة'));
    await tester.pumpAndSettle();
    expect(find.text('حذافة (الشيماء)'), findsOneWidget);
    expect(find.text('أبو سلمة عبدالله بن عبدالأسد'), findsOneWidget);
    expect(find.text('من ثويبة'), findsOneWidget);
    await tester.ensureVisible(find.text('أجداده'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أجداده'));
    await tester.pumpAndSettle();
    expect(find.text('وهب بن عبد مناف'), findsOneWidget);
    expect(find.text('برة بنت عبدالعزى'), findsOneWidget);
    await tester.ensureVisible(find.text('زوجاته'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('زوجاته'));
    await tester.pumpAndSettle();
    expect(find.text('أم المؤمنين خديجة بنت خويلد'), findsOneWidget);
  });

  testWidgets('opening a person card shows full nasab and masks for members', (
    tester,
  ) async {
    final store = memoryStore(
      persons: samplePersons,
      marriages: sampleMarriages,
      events: sampleEvents,
      selectedId: 7,
    );
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('البطاقة'));
    await tester.pumpAndSettle();
    expect(
      find.text('المهدي بن عبدالله بن سالم بن برعاص بن عدنان بن آدم'),
      findsOneWidget,
    );
    expect(find.text('+218-92-0000002'), findsOneWidget);

    // Masking comes from the server: a member's card arrives without it.
    fakeOf(store).maskedOnCard = const ['phone', 'current_place'];
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('البطاقة'));
    await tester.pumpAndSettle();
    expect(find.text('+218-92-0000002'), findsNothing);
    expect(find.text('محجوب حسب الصلاحية'), findsWidgets);
  });

  testWidgets('add person form validates and saves', (tester) async {
    final store = memoryStore(
      persons: samplePersons,
      marriages: sampleMarriages,
      events: sampleEvents,
      selectedId: 7,
    );
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('إضافة فرد'));

    await tester.pumpAndSettle();

    await tester.tap(find.text('إضافة فرد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    expect(find.text('يرجى إدخال الاسم الأول.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *'),
      'يوسف',
    );
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    expect(store.persons.length, 11);
    expect(store.selected!.firstName, 'يوسف');
    expect(store.selected!.fatherId, 7);
  });

  testWidgets('empty tree shows start screen and adds the first ancestor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = memoryStore(
      persons: const [],
      marriages: const [],
      events: const [],
    );
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    expect(find.text('الشجرة فارغة'), findsOneWidget);

    await tester.tap(find.text('إضافة الجد الأول'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *'),
      'آدم',
    );
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    expect(store.persons.length, 1);
    expect(store.persons.first.fatherId, isNull);
    expect(find.text('الشجرة فارغة'), findsNothing);
  });
}
