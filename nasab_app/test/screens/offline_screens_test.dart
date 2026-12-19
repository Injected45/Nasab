import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/person_form_screen.dart';
import 'package:nasab_app/state/auth_store.dart';
import 'package:nasab_app/state/family_store.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

/// `/me` that answers when the test says so.
class SlowAuthApi extends FakeAuthApi {
  final answer = Completer<Me>();

  @override
  Future<Me> me() => answer.future;
}

void main() {
  late FakeFamilyRepository repo;

  setUp(() => repo = FakeFamilyRepository()..checkVersions = true);

  Future<FamilyStore> pumpThenLoseConnection(WidgetTester tester, {Size size = const Size(430, 900)}) async {
    final store = await pumpApp(tester, repo: repo, size: size);
    repo.offline = true;
    await store.refresh();
    await tester.pumpAndSettle();
    return store;
  }

  Future<void> openCard(WidgetTester tester, int id) async {
    openPerson(tester.element(find.byType(Scaffold).first), id);
    await tester.pumpAndSettle();
  }

  testWidgets('a person page opens offline without an error, and can be edited', (tester) async {
    final store = await pumpThenLoseConnection(tester, size: const Size(430, 2800));
    await openCard(tester, 7);
    expect(find.text(ApiException.connection), findsNothing);
    expect(find.textContaining('بلا اتصال'), findsNothing, reason: 'nothing is missing');
    expect(find.text(repo.persons[7]!.phone!), findsOneWidget);
    expect(find.text(repo.persons[7]!.audioTitle!), findsOneWidget);
    expect(find.text('رفع صورة'), findsOneWidget);
    expect(find.text('لا توجد تغييرات مسجلة.'), findsOneWidget);

    await tester.tap(find.text('تعديل'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *').first, 'المهدي الجديد');
    await tester.ensureVisible(find.text('رقم الهاتف (بيانات حساسة)'));
    expect(find.text('يظهر ويُعدَّل عند عودة الاتصال.'), findsNothing);
    await tester.enterText(find.widgetWithText(TextFormField, 'رقم الهاتف (بيانات حساسة)').first, '+218915550188');
    await tester.ensureVisible(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();

    expect(find.text(kSavedOnDevice), findsOneWidget);
    expect(find.text('لم يُرسل بعد'), findsOneWidget);
    expect(find.text('المهدي الجديد'), findsWidgets);
    expect(find.text('+218915550188'), findsOneWidget);
    expect(store.unsentCount, 1);

    // The connection returns by itself: nobody touches anything.
    repo.offline = false;
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(store.offline, isFalse);
    expect(repo.persons[7]!.firstName, 'المهدي الجديد');
    expect(find.text('لم يُرسل بعد'), findsNothing);
    expect(find.textContaining('بلا اتصال'), findsNothing);
    expect(repo.persons[7]!.phone, '+218915550188');
    expect(find.text('+218915550188'), findsOneWidget);
  });

  // A phone updated from an older build and opened before it has synced.
  testWidgets('a device that never got the private fields says so', (tester) async {
    final store = FamilyStore(repo: repo, cache: MemorySnapshotCache());
    final me = Me.fromJson(meFor('super_admin'));
    store.attachMe(me);
    await store.start(owner: me.cacheOwner);
    await store.cache.named('pack').clear();
    await store.vault.named('pack').clear();
    repo.offline = true;
    tester.view.physicalSize = const Size(430, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final old = FamilyStore(repo: repo, cache: store.cache, vault: store.vault);
    await tester.pumpWidget(NasabApp(auth: await signedInAuth(me: meFor('super_admin')), store: old));
    await tester.pumpAndSettle();
    await openCard(tester, 7);
    expect(find.textContaining('بلا اتصال: رقم الهاتف'), findsOneWidget);
    expect(find.text('محجوب حسب الصلاحية'), findsNothing, reason: 'not hidden from him, only not on the device');
    await tester.tap(find.text('تعديل'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('رقم الهاتف (بيانات حساسة)'));
    expect(find.text('يظهر ويُعدَّل عند عودة الاتصال.'), findsWidgets);
  });

  testWidgets('a page that finds the connection gone turns to the device by itself', (tester) async {
    final store = await pumpApp(tester, repo: repo);
    repo.offline = true;
    await openCard(tester, 7);
    expect(store.offline, isTrue);
    expect(find.text('تعديل'), findsOneWidget);
    expect(find.text(ApiException.connection), findsNothing);
  });

  testWidgets('the page of someone added offline stays his page after he is sent', (tester) async {
    final store = await pumpThenLoseConnection(tester);
    await store.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
    await openCard(tester, store.selectedId);
    expect(find.text('لم يُرسل بعد'), findsOneWidget);

    repo.offline = false;
    await store.refresh();
    await tester.pumpAndSettle();
    expect(find.text('يوسف'), findsWidgets);
    expect(find.textContaining('هذا السجل لم يعد موجوداً'), findsNothing);
    expect(find.text('لم يُرسل بعد'), findsNothing);
    expect(find.text('تعديل'), findsOneWidget);
  });

  testWidgets('a form open while its batn is sent keeps the choice', (tester) async {
    final store = await pumpThenLoseConnection(tester, size: const Size(430, 1900));
    final m = await store.addMarriage(husbandId: 9, wifeName: 'سعاد', originType: Marriage.outsideLabel);
    await store.addPerson(Person(id: 0, firstName: 'يوسف', fatherId: 9, marriageId: m.id));
    final son = store.deviceCard(store.selectedId)!;
    unawaited(Navigator.push(
      tester.element(find.byType(Scaffold).first),
      MaterialPageRoute<void>(builder: (_) => PersonFormScreen(editing: son)),
    ));
    await tester.pumpAndSettle();

    repo.offline = false;
    await store.refresh();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('سعاد'), findsWidgets);
    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم الأول الرسمي *').first, 'يوسف الصديق');
    await tester.ensureVisible(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ مباشرة في الشجرة'));
    await tester.pumpAndSettle();
    final saved = repo.persons.values.singleWhere((p) => p.firstName == 'يوسف الصديق');
    expect(repo.marriages[saved.marriageId]!.wifeName, 'سعاد');
  });

  testWidgets('the strip counts what waits and opens the list', (tester) async {
    final store = await pumpThenLoseConnection(tester);
    expect(find.textContaining('وضع عدم الاتصال'), findsOneWidget);
    await store.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7), selectNew: false);
    await tester.pumpAndSettle();
    expect(find.textContaining('تعديلات بانتظار الإرسال: 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('connection-strip')));
    await tester.pumpAndSettle();
    expect(find.text('إضافة «يوسف» ابن المهدي'), findsOneWidget);

    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(store.unsent, isEmpty);
    expect(find.text('لا توجد تعديلات بانتظار الإرسال.'), findsOneWidget);
  });

  testWidgets('a conflict shows both values and keeps the one chosen', (tester) async {
    final store = await pumpThenLoseConnection(tester);
    await store.setBio(9, 'نبذة مني');
    repo.serverEdit(repo.persons[9]!.copyWith(bio: 'نبذة من غيري', version: repo.persons[9]!.version + 1));
    repo.offline = false;
    await store.refresh();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('connection-strip')));
    await tester.pumpAndSettle();
    expect(find.text('الحالي: نبذة من غيري'), findsOneWidget);
    expect(find.text('تعديلك: نبذة مني'), findsOneWidget);
    await tester.tap(find.text('حفظ تعديلي'));
    await tester.pumpAndSettle();
    expect(repo.persons[9]!.bio, 'نبذة مني');
    expect(store.unsent, isEmpty);
  });

  testWidgets('signing out with unsent work asks first', (tester) async {
    final store = await pumpThenLoseConnection(tester, size: const Size(430, 1900));
    await store.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7), selectNew: false);
    await tester.tap(find.text('الإدارة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تسجيل الخروج'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لديك تعديلات لم تُرسل بعد (1)'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(store.unsentCount, 1);
  });

  group('opening with a saved session', () {
    late MemoryTokenStore tokens;
    late MemorySnapshotCache cache;
    late SlowAuthApi api;
    late AuthStore auth;

    Future<FamilyStore> launch(WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final me = Me.fromJson(meFor('super_admin'));
      cache = MemorySnapshotCache();
      await (FamilyStore(repo: repo, cache: cache)..attachMe(me)).start(owner: me.cacheOwner);
      tokens = MemoryTokenStore();
      await tokens.write('saved');
      await tokens.writeMe(me.toJson());
      api = SlowAuthApi();
      auth = AuthStore(api, tokens);
      final store = FamilyStore(repo: repo, cache: cache);
      await tester.pumpWidget(NasabApp(auth: auth, store: store));
      unawaited(auth.bootstrap());
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets('the app is there before the server answers', (tester) async {
      final store = await launch(tester);
      expect(api.answer.isCompleted, isFalse);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(store.persons, hasLength(10));
    });

    testWidgets('a server in trouble does not sign anyone out', (tester) async {
      await launch(tester);
      api.answer.completeError(const ApiException(500, ApiException.generic));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(await tokens.read(), 'saved');
    });

    testWidgets('a 401 signs out', (tester) async {
      final store = await launch(tester);
      api.answer.completeError(const ApiException(401, 'يرجى تسجيل الدخول.'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login-submit')), findsOneWidget);
      expect(store.persons, isEmpty);
      expect(await tokens.read(), isNull);
    });

    testWidgets('a role changed meanwhile loads the tree afresh', (tester) async {
      final store = await launch(tester);
      final snapshots = repo.snapshotCalls;
      api.answer.complete(Me.fromJson(meFor('member')));
      await tester.pumpAndSettle();
      expect(store.me!.role.apiValue, 'member');
      expect(repo.snapshotCalls, snapshots + 1);
      expect(cache.data!['owner'], '1:member:m');
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });
}
