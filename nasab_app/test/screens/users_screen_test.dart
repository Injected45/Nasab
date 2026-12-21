import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/users_screen.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

void main() {
  testWidgets('a subscriber is registered by his name in the tree, and sees his line up to the top by default',
      (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تسجيل مشترك'));
    await tester.pumpAndSettle();
    expect(find.text('يرى نسبه حتى'), findsOneWidget);
    expect(find.text('بموافقتي'), findsOneWidget, reason: 'he adds through review unless told otherwise');
    await tester.tap(find.text('اسمه في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'الاسم')).controller!.text, startsWith('المهدي'),
        reason: 'his name comes from the tree');
    await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550124');
    // Up to his grandfather سالم, and he adds nothing.
    await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سالم (أبو سالم)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('لا يضيف'));
    await tester.tap(find.text('تسجيل'));
    await tester.pumpAndSettle();

    expect(find.text('اسمه في الشجرة'), findsNothing, reason: 'sheet closed');
    final made = repo.accounts.single;
    expect((made.phone, made.role, made.linkedPersonId, made.viewScope, made.viewRootPersonId),
        ('+218915550124', AppRole.viewer, 7, 'line', 4));
    expect(find.textContaining('يرى نسبه حتى سالم وذريته'), findsOneWidget, reason: 'list reloaded');
    expect(find.text('0915550124'), findsOneWidget, reason: 'the number as people write it');
  });

// Owner, 2026-12-22: «يسمح له برؤية إخوته وفروعهم … أعمامه وفروعهم وهكذا».
  // المهدي (7): 7 → عبدالله 6 → سالم 4 → برعاص 3 → عدنان 2 → آدم 1.
  testWidgets('a subscriber sees wider step by step, with the names counted, never above his ceiling', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();
    Future<void> choose(Finder field, String item) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).last);
      await tester.pumpAndSettle();
    }

    final reach = find.byType(DropdownButtonFormField<int?>).first;
    final branches = find.widgetWithText(DropdownButtonFormField<int?>, 'ويرى من الفروع');
    String seen() => tester.widget<Text>(find.byKey(const ValueKey('seen-count'))).data!;

    await tester.tap(find.text('تسجيل مشترك'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اسمه في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550125');
    await choose(reach, 'برعاص (الجد الجامع للفرع)');
    expect(seen(), 'الأسماء التي يراها: 4 من 10', reason: 'his line up to برعاص and his own');

    // His father's grandfather's branch: برعاص and all under him.
    await choose(branches, 'أعمام أبيه وفروعهم');
    expect(seen(), 'الأسماء التي يراها: 8 من 10');
    await tester.tap(find.text('تسجيل'));
    await tester.pumpAndSettle();
    var made = repo.accounts.single;
    expect((made.viewRootPersonId, made.viewBranchPersonId), (3, 3));
    expect(find.textContaining('يرى نسبه حتى برعاص وأعمام أبيه وفروعهم'), findsOneWidget);

    // A lower ceiling takes the branches above it back to his own.
    await tester.tap(find.text(made.name));
    await tester.pumpAndSettle();
    await choose(reach, 'سالم (أبو سالم)');
    expect(seen(), 'الأسماء التي يراها: 3 من 10');
    await choose(branches, 'إخوته وفروعهم');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    made = repo.accounts.single;
    expect((made.viewRootPersonId, made.viewBranchPersonId), (4, 6));
    expect(find.textContaining('يرى نسبه حتى سالم وإخوته وفروعهم'), findsOneWidget);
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

    await repo.createUser({'name': 'من جهاز آخر', 'phone': '+218915550199', 'role': 'member', 'linked_person_id': 7});
    await tester.fling(find.byType(RefreshIndicator), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('من جهاز آخر'), findsOneWidget);
  });
}
