import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/unsent_screen.dart';
import 'package:nasab_app/screens/users_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/widgets/source_images_card.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus/share_plus.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart' show SharePlatform;

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

class FakeShare extends Fake with MockPlatformInterfaceMixin implements SharePlatform {
  ShareParams? shared;

  @override
  Future<ShareResult> share(ShareParams params) async {
    shared = params;
    return const ShareResult('', ShareResultStatus.success);
  }
}

const request = ChangeRequestItem(
  id: 5,
  kind: RequestKind.add,
  status: RequestStatus.pending,
  payload: {'first_name': 'يوسف', 'father_id': 7},
  requesterName: 'عضو',
);

/// The management tab, the accounts and the pictures without a connection.
void main() {
  late FakeFamilyRepository repo;

  setUp(() {
    repo = FakeFamilyRepository()
      ..checkVersions = true
      ..requests = [request]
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
      ];
  });

  Future<FamilyStore> admin(WidgetTester tester) async {
    final store = await pumpApp(tester, repo: repo, size: const Size(430, 3200));
    repo.offline = true;
    await store.refresh();
    await tester.tap(find.text('الإدارة'));
    await tester.pumpAndSettle();
    return store;
  }

  Future<void> reconnect(WidgetTester tester, FamilyStore store) async {
    repo.offline = false;
    await store.refresh();
    await tester.pumpAndSettle();
    expect([for (final o in store.unsent) '${o.kind.name}: ${o.error}'], isEmpty);
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    Navigator.push(tester.element(find.byType(Scaffold).first), MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
  }

  testWidgets('a request is approved and the privacy changed', (tester) async {
    final store = await admin(tester);
    await tester.tap(find.text('اعتماد ونشر'));
    await tester.pumpAndSettle();
    expect(find.text(kSavedOnDevice), findsOneWidget);
    expect(find.text('لا توجد طلبات معلقة.'), findsOneWidget);
    expect(store.persons.map((p) => p.firstName), contains('يوسف'));

    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);

    await reconnect(tester, store);
    expect(repo.persons.values.map((p) => p.firstName), contains('يوسف'));
    expect(repo.hideSensitive, isFalse);
  });

  testWidgets('a refusal with its reason', (tester) async {
    final store = await admin(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'رفض'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'سبب الرفض (اختياري)'), 'مكرر');
    await tester.tap(find.widgetWithText(FilledButton, 'رفض'));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد طلبات معلقة.'), findsOneWidget);
    await reconnect(tester, store);
    expect(repo.writes.last, {'reject': 5, 'note': 'مكرر'});
  });

  testWidgets('the password dialog says when the new one begins', (tester) async {
    final store = await admin(tester);
    await tester.tap(find.text('كلمة المرور'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'password');
    await tester.enterText(find.byType(TextField).last, 'new-password');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تبقى كلمة المرور الحالية سارية'), findsOneWidget);
    await reconnect(tester, store);
    expect(repo.password, 'new-password');
  });

  testWidgets('the export is made here and handed to the share sheet', (tester) async {
    final share = FakeShare();
    final real = SharePlatform.instance;
    SharePlatform.instance = share;
    addTearDown(() => SharePlatform.instance = real);
    await admin(tester);
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    expect(share.shared!.fileNameOverrides!.single, matches(r'^nasab-baraas-\d{4}-\d\d-\d\d\.json$'));
    final text = utf8.decode(await share.shared!.files!.single.readAsBytes());
    final file = jsonDecode(text) as Map<String, dynamic>;
    expect(file['totalPersons'], 10);
    final seventh = (file['data'] as List).cast<Map<String, dynamic>>().firstWhere((p) => p['id'] == 7);
    expect(seventh['phone'], repo.persons[7]!.phone);

    await tester.tap(find.text('GEDCOM'));
    await tester.pumpAndSettle();
    expect(share.shared!.fileNameOverrides!.single, endsWith('.ged'));
  });

  testWidgets('an account is made and another changed', (tester) async {
    final store = await admin(tester);
    await push(tester, const UsersScreen());
    expect(find.text('عضو'), findsWidgets);
    await tester.tap(find.text('دعوة عضو'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'الاسم'), 'جديد');
    await tester.enterText(find.widgetWithText(TextField, 'رقم الهاتف (للدخول)'), '+218915550102');
    await tester.enterText(find.widgetWithText(TextField, 'كلمة مرور مؤقتة (8 أحرف على الأقل)'), 'temp12345');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();
    expect(find.text('رقم الهاتف مستخدم لحساب آخر.'), findsOneWidget, reason: 'known without asking the server');
    await tester.enterText(find.widgetWithText(TextField, 'رقم الهاتف (للدخول)'), '+218915550103');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();
    expect(find.text('دعوة عضو جديد'), findsNothing);
    expect(find.text('جديد'), findsOneWidget);
    expect(find.text('لم يُرسل بعد'), findsOneWidget);
    await reconnect(tester, store);
    expect(repo.accounts.map((u) => u.name), ['عضو', 'جديد']);
    expect(find.text('لم يُرسل بعد'), findsNothing);
  });

  testWidgets('a picture without a connection, on the web, says so and is not lost sight of', (tester) async {
    final real = SourceImagesCard.pick;
    addTearDown(() => SourceImagesCard.pick = real);
    SourceImagesCard.pick = () async => ('page.jpg', Uint8List.fromList([1]));
    await admin(tester);
    await push(tester, const PersonDetailScreen(personId: 7));
    await tester.tap(find.text('رفع صورة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('source-title')), 'كتاب');
    await tester.tap(find.text('رفع'));
    await tester.pumpAndSettle();
    expect(find.text(ApiException.connection), findsOneWidget);
    expect(find.text('رفع صورة'), findsOneWidget, reason: 'ready to try again');
  });

  testWidgets('a person deleted on his own page', (tester) async {
    final store = await admin(tester);
    await push(tester, const PersonDetailScreen(personId: 9));
    await tester.tap(find.byTooltip('حذف الاسم'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(find.byType(PersonDetailScreen), findsNothing);
    expect(find.text(kSavedOnDevice), findsOneWidget);
    await reconnect(tester, store);
    expect(repo.persons[9], isNull);
  });

  testWidgets('the list names every kind of change, and never a password', (tester) async {
    final store = await admin(tester);
    await store.approve(store.requests.single);
    await store.deletePerson(8);
    await store.mergePersons(10, 4);
    await store.addFatherOf(1, 'الجد');
    await store.postEvent(type: EventType.gathering, title: 'لقاء');
    await store.removeEvent(1);
    await store.setHideSensitive(false);
    await store.changePassword('password', 'new-password');
    await store.saveAccount(null, {'name': 'جديد', 'phone': '+218915550103', 'role': 'member', 'password': 'temp12345'});
    await store.saveAccount(store.userById(2), {'phone': '+218915550104', 'password': 'temp54321'});
    await store.deleteNarration(4);
    await push(tester, const UnsentScreen());
    for (final line in [
      'اعتماد طلب: إضافة «يوسف» ابن المهدي',
      'حذف «إبراهيم» وذريته (1)',
      'دمج «سالم (مكرر للفحص)» في «سالم»',
      'إضافة «الجد» أبًا لـ آدم',
      'نشر إشعار «لقاء»',
      'حذف الإشعار «لقاء صلة الرحم السنوي»',
      'إتاحة البيانات الحساسة للأعضاء',
      'تغيير كلمة المرور',
      'إنشاء حساب «جديد»',
      'تعديل حساب «عضو»',
      'تغيير: الهاتف، كلمة المرور',
      'حذف مروية سالم',
    ]) {
      await tester.scrollUntilVisible(find.text(line), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text(line), findsOneWidget);
    }
    for (final secret in ['new-password', 'temp12345', 'temp54321']) {
      expect(find.textContaining(secret), findsNothing);
    }
    await reconnect(tester, store);
    expect(find.text('لا توجد تعديلات بانتظار الإرسال.'), findsOneWidget);
  });
}
