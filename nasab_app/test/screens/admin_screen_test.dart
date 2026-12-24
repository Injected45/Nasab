import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/state/auth_store.dart';
import 'package:provider/provider.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

class FakeLauncher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

Future<void> openAdmin(WidgetTester tester) async {
  await tester.tap(find.text('الإدارة'));
  await tester.pumpAndSettle();
}

const pending = ChangeRequestItem(
  id: 5,
  kind: RequestKind.add,
  status: RequestStatus.pending,
  payload: {'first_name': 'يوسف', 'father_id': 7},
  requesterName: 'عضو',
);

void main() {
  testWidgets('members see their own requests, no merge and no user management', (tester) async {
    await pumpApp(tester, role: 'member');
    await openAdmin(tester);

    expect(find.text('طلباتي'), findsOneWidget);
    expect(find.text('أداة دمج السجلات المكررة'), findsNothing);
    expect(find.text('إدارة المستخدمين'), findsNothing);
    expect(find.text('الإدارة العليا'), findsNothing, reason: 'no role switcher');
  });

  testWidgets('approving calls the API and removes the request', (tester) async {
    final repo = FakeFamilyRepository()..requests = [pending];
    await pumpApp(tester, repo: repo, size: const Size(430, 1600));
    await openAdmin(tester);

    expect(find.text('إضافة «يوسف» ابن المهدي'), findsOneWidget);
    await tester.ensureVisible(find.text('اعتماد ونشر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اعتماد ونشر'));
    await tester.pumpAndSettle();

    expect(repo.requests, isEmpty);
    expect(find.text('لا توجد طلبات معلقة.'), findsOneWidget);
  });

  // Owner, 2026-12-24: a daughter's request read «إضافة «فاطمة» ابن المهدي».
  testWidgets('a daughter\'s request says «بنت», a son\'s «ابن»', (tester) async {
    final repo = FakeFamilyRepository()
      ..requests = [
        pending,
        const ChangeRequestItem(
          id: 6,
          kind: RequestKind.add,
          status: RequestStatus.pending,
          payload: {'first_name': 'فاطمة', 'father_id': 7, 'gender': 'female'},
          requesterName: 'عضو',
        ),
      ];
    await pumpApp(tester, repo: repo, size: const Size(430, 1600));
    await openAdmin(tester);

    expect(find.text('إضافة «فاطمة» بنت المهدي'), findsOneWidget);
    expect(find.text('إضافة «فاطمة» ابن المهدي'), findsNothing);
    expect(find.text('إضافة «يوسف» ابن المهدي'), findsOneWidget);
  });

  // Owner, 2026-12-23: a member proposes a wife, or her corrected name.
  testWidgets('a wife\'s requests say whose wife, and approving one adds her', (tester) async {
    final repo = FakeFamilyRepository()
      ..requests = [
        const ChangeRequestItem(
          id: 5,
          kind: RequestKind.wifeAdd,
          status: RequestStatus.pending,
          payload: {'wife_name': 'سعاد', 'origin_type': 'outside', 'wife_info': 'القبيلة: العواقير'},
          personId: 6,
          requesterName: 'عضو',
        ),
        const ChangeRequestItem(
          id: 6,
          kind: RequestKind.wifeEdit,
          status: RequestStatus.pending,
          payload: {'marriage_id': 103, 'wife_name': 'كريمة'},
          personId: 6,
          requesterName: 'عضو',
        ),
      ];
    final store = await pumpApp(tester, repo: repo, size: const Size(430, 1600));
    await openAdmin(tester);

    expect(find.text('إضافة الزوجة «سعاد» إلى عبدالله'), findsOneWidget);
    expect(find.text('القبيلة: العواقير'), findsOneWidget);
    expect(find.text('تعديل اسم زوجة عبدالله'), findsOneWidget);
    expect(find.textContaining('اسم الزوجة: '), findsOneWidget);
    expect(find.textContaining('marriage_id'), findsNothing);

    await tester.ensureVisible(find.text('اعتماد ونشر').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اعتماد ونشر').first);
    await tester.pumpAndSettle();
    expect(store.genealogy.marriagesOf(6).map((m) => m.wifeName), contains('سعاد'));
    expect(repo.requests.single.id, 6);
  });

  testWidgets('export polls until done, then opens the download', (tester) async {
    final launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 2400));
    await openAdmin(tester);

    await tester.ensureVisible(find.text('GEDCOM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GEDCOM'));
    await tester.pump();
    expect(find.text('جارٍ تجهيز الملف…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(repo.exportPolls, 1);
    expect(launcher.launched.single, contains('signature='));
    expect(find.text('تم تجهيز نسخة (GEDCOM) للتنزيل.'), findsOneWidget);
  });

  testWidgets('logout clears the cached tree', (tester) async {
    final store = await pumpApp(tester, size: const Size(430, 1600));
    await openAdmin(tester);
    await tester.ensureVisible(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();

    expect(store.persons, isEmpty);
    expect(find.text('تسجيل الدخول'), findsWidgets);
  });

  // Final review #2: any sign-out (401, deactivation) clears the tree.
  testWidgets('a 401 clears the cached tree too', (tester) async {
    final store = await pumpApp(tester);
    final auth = Provider.of<AuthStore>(tester.element(find.byType(Scaffold).first), listen: false);
    auth.onUnauthorized();
    await tester.pumpAndSettle();
    expect(store.persons, isEmpty);
  });

  // Found on the emulator: the admin tab loaded its lists once at login, so a
  // request made afterwards never appeared under «طلباتي».
  testWidgets('returning to the admin tab reloads the requests', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, role: 'member', repo: repo, size: const Size(430, 1600));
    await openAdmin(tester);
    expect(find.text('لم تقدّم أي طلبات بعد.'), findsOneWidget);

    repo.requests = [pending];
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await openAdmin(tester);

    expect(find.text('إضافة «يوسف» ابن المهدي'), findsOneWidget);
  });
}
