import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/screens/users_screen.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

void main() {
  testWidgets('inviting an account closes the sheet and shows it in the list', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دعوة عضو'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'الاسم'), 'QA Two');
    await tester.enterText(find.widgetWithText(TextField, 'رقم الهاتف (للدخول)'), '+218915550124');
    await tester.enterText(find.widgetWithText(TextField, 'كلمة مرور مؤقتة (8 أحرف على الأقل)'), 'temp12345');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();

    expect(find.text('دعوة عضو جديد'), findsNothing, reason: 'sheet closed');
    expect(find.text('QA Two'), findsOneWidget, reason: 'list reloaded');
  });

  testWidgets('pull to refresh picks up accounts created elsewhere', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    await repo.createUser({'name': 'من جهاز آخر', 'phone': '+218915550199', 'role': 'member'});
    await tester.fling(find.byType(RefreshIndicator), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('من جهاز آخر'), findsOneWidget);
  });
}
