import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  testWidgets('signed-in app loads the tree and every tab renders', (tester) async {
    await pumpApp(tester);
    expect(find.text('نسب برعاص'), findsWidgets);
    expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget);

    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    expect(find.text('عمود النسب الصاعد (حتى الجذر الأعلى)'), findsOneWidget);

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
    expect(find.text('أداة دمج السجلات المكررة'), findsOneWidget);
    expect(find.text('حسابي'), findsOneWidget);
  });

  testWidgets('the selected person starts at the account\'s linked person', (tester) async {
    final store = await pumpApp(tester);
    expect(store.selectedId, 7);
    expect(find.text('المهدي'), findsWidgets);
  });

  testWidgets('add person form validates and saves through the API', (tester) async {
    final store = await pumpApp(tester, size: const Size(430, 1700));

    await tester.tap(find.text('إضافة فرد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    expect(find.text('يرجى إدخال الاسم الأول.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *'), 'يوسف');
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    expect(store.persons.length, 11);
    expect(store.selected.firstName, 'يوسف');
    expect(store.selected.fatherId, 7);
  });
}
