import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/theme/app_theme.dart';

import 'fakes/fake_auth_api.dart';

void main() {
  setUp(() => AppTheme.useGoogleFonts = false);

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(NasabApp(auth: await signedInAuth(), store: FamilyStore.memory()));
    await tester.pumpAndSettle();
  }

  testWidgets('app boots and every tab renders', (tester) async {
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
  });

  testWidgets('opening a person card shows full nasab and masks for members', (tester) async {
    final store = FamilyStore.memory();
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(NasabApp(auth: await signedInAuth(), store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('البطاقة'));
    await tester.pumpAndSettle();
    expect(find.text('المهدي بن عبدالله بن سالم بن برعاص بن عدنان بن آدم'), findsOneWidget);
    expect(find.text('+218-92-0000002'), findsOneWidget);

    store.setRole(AppRole.member);
    await tester.pumpAndSettle();
    expect(find.text('+218-92-0000002'), findsNothing);
    expect(find.text('محجوب حسب الصلاحية'), findsWidgets);
  });

  testWidgets('add person form validates and saves', (tester) async {
    final store = FamilyStore.memory();
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(NasabApp(auth: await signedInAuth(), store: store));
    await tester.pumpAndSettle();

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
