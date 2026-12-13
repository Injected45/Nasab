import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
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

  testWidgets('each account says when it last signed in, or that it never has', (tester) async {
    final repo = FakeFamilyRepository()
      ..accounts = [
        UserAccount(
          id: 1,
          name: 'دخل',
          phone: '+218915550101',
          role: AppRole.member,
          roleLabel: 'عضو',
          scopeLabel: '',
          isActive: true,
          lastLoginAt: DateTime(2026, 12, 1, 8, 0),
          lastSeenAt: DateTime(2026, 12, 3, 9, 5),
        ),
        const UserAccount(
          id: 2,
          name: 'لم',
          phone: '+218915550102',
          role: AppRole.member,
          roleLabel: 'عضو',
          scopeLabel: '',
          isActive: true,
        ),
      ];
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    expect(find.text('آخر فتح للتطبيق: 2026/12/3 - 09:05'), findsOneWidget);
    expect(find.text('لم يدخل بعد'), findsOneWidget);
    expect(find.text('لم يدخل بعد: 1 من 2'), findsOneWidget);
  });

  testWidgets('an account\'s additions and edits open from its row', (tester) async {
    final repo = FakeFamilyRepository()
      ..accounts = [
        const UserAccount(
          id: 2,
          name: 'عضو',
          phone: '+218915550102',
          role: AppRole.member,
          roleLabel: 'عضو',
          scopeLabel: '',
          isActive: true,
        ),
      ]
      ..activity = {
        2: const UserActivity(added: 4, edited: 2, pending: 1, truncated: true, items: [
          ActivityItem(action: 'request.add', personName: 'سالم بن علي', status: RequestStatus.pending),
          ActivityItem(action: 'person.updated', personId: 7, personName: 'محمد بن علي', fields: ['nickname']),
        ]),
      };
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    // A narrow phone: neither the list of accounts nor the activity may
    // overflow. The dashboard underneath is not what is checked here.
    final errors = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.toString());
    tester.view.physicalSize = const Size(360, 1400);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإضافات والتعديلات'));
    await tester.pumpAndSettle();
    FlutterError.onError = report;
    expect(errors.where((e) => e.contains('users_screen.dart') || e.contains('user_activity_screen.dart')), isEmpty);

    expect(find.text('الإضافات: 4 • التعديلات: 2 • بانتظار المراجعة: 1'), findsOneWidget);
    expect(find.text('تظهر أحدث 2 عملية فقط.'), findsOneWidget);
    expect(find.text('طلب إضافة — سالم بن علي'), findsOneWidget);
    expect(find.text('بانتظار المراجعة'), findsOneWidget);
    expect(find.text('تعديل — محمد بن علي'), findsOneWidget);
    expect(find.text('تغيير: الكنية'), findsOneWidget);
    expect(find.textContaining('آخر تسجيل دخول: لم يدخل بعد'), findsOneWidget);

    await tester.tap(find.text('تعديل — محمد بن علي'));
    await tester.pumpAndSettle();
    expect(find.byType(PersonDetailScreen), findsOneWidget);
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
