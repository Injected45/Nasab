import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/screens/auth_gate.dart';
import 'package:nasab_app/screens/welcome_screen.dart';
import 'package:nasab_app/state/auth_store.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/theme/app_theme.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_family_repository.dart';

void main() {
  late MemorySnapshotCache cache;
  late MemorySnapshotCache vault;
  setUp(() {
    cache = MemorySnapshotCache();
    vault = MemorySnapshotCache();
  });

  Widget app(AuthStore auth, Widget home) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: FamilyStore(repo: FakeFamilyRepository(), cache: cache, vault: vault)),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  );

  late AuthStore auth;
  late MemoryTokenStore tokens;
  late FakeAuthApi api;

  Future<void> pump(
    WidgetTester tester, {
    String? savedToken,
    bool tokenValid = true,
    Widget home = const Scaffold(body: Text('HOME')),
  }) async {
    tokens = MemoryTokenStore();
    if (savedToken != null) await tokens.write(savedToken);
    api = FakeAuthApi()..tokenValid = tokenValid;
    auth = AuthStore(api, tokens);
    await tester.pumpWidget(
      app(
        auth,
        Directionality(
          textDirection: TextDirection.rtl,
          child: AuthGate(signedIn: home),
        ),
      ),
    );
    await auth.bootstrap();
    await tester.pumpAndSettle();
  }

  // The countdown ticks every second: settle by steps, not pumpAndSettle.
  Future<void> step(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> askCode(WidgetTester tester, String phone) async {
    await tester.enterText(find.byKey(const Key('login-phone')), phone);
    await tester.tap(find.byKey(const Key('login-submit')));
    await step(tester);
  }

  testWidgets('no token → login screen', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
    expect(find.byKey(const Key('login-password')), findsNothing, reason: 'there is no password any more');
  });

  testWidgets('an empty or wrong phone is refused before calling the server', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('login-submit')));
    await step(tester);
    expect(find.text('يرجى إدخال رقم الهاتف.'), findsOneWidget);
    await askCode(tester, '12');
    expect(find.text('رقم الهاتف غير صالح.'), findsOneWidget);
    expect(api.codesFor, isEmpty);
  });

  testWidgets('a phone nobody registered gets no code', (tester) async {
    await pump(tester);
    await askCode(tester, '0915550199');
    expect(find.text('هذا الرقم غير مسجل في التطبيق. تواصل مع إدارة التطبيق لتسجيلك.'), findsOneWidget);
    expect(find.byKey(const Key('login-code')), findsNothing);
  });

  testWidgets('the code from WhatsApp opens the app; the number is written as at home', (tester) async {
    await pump(tester);
    await askCode(tester, '٠٩١٠٠٠٠٠٠٠');
    expect(api.codesFor, ['+218910000000'], reason: 'one form for every number');
    expect(find.text('091••••000'), findsOneWidget);
    expect(find.text('إعادة الإرسال بعد 1:00'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('login-code')), '111111');
    await step(tester);
    expect(find.text('رمز التحقق غير صحيح. بقيت لك محاولتان.'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);

    await tester.enterText(find.byKey(const Key('login-code')), '123456');
    await step(tester);
    expect(find.byKey(const Key('welcome-enter')), findsOneWidget, reason: 'sent as soon as the six digits are in');
    expect(await tokens.read(), 't1');
    expect(auth.me!.roleLabel, 'الإدارة العليا');
    expect(auth.me!.capabilities.merge, isTrue);
  });

  // Owner, 2026-12-22: after the code and before the app, a welcome only.
  testWidgets('signed in with the code, he is welcomed by his name before the app', (tester) async {
    _Session.started = 0;
    // A tall phone, where the welcome has room to spare.
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, home: const _Session());
    await askCode(tester, '0910000000');
    // The keyboard is up for the code, and goes down as the welcome comes.
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(find.byKey(const Key('login-code')), '123456');
    await step(tester);
    final verseAt = tester.getTopLeft(find.byKey(const Key('welcome-verse')));
    tester.view.resetViewInsets();
    await step(tester);
    expect(tester.getTopLeft(find.byKey(const Key('welcome-verse'))), verseAt, reason: 'it does not slide down');

    expect(find.text(WelcomeScreen.verseLines), findsOneWidget);
    expect(find.text(WelcomeScreen.welcome), findsOneWidget);
    expect(find.text('يا مدير'), findsOneWidget, reason: 'the name the account signed in with');
    expect(find.text(WelcomeScreen.maker), findsOneWidget);
    expect(find.text('${WelcomeScreen.charity}\n${WelcomeScreen.prayer}'), findsOneWidget);
    // The app is already there under it, reading the tree.
    expect(_Session.started, 1);

    await tester.tap(find.byKey(const Key('welcome-enter')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('welcome-enter')), findsNothing);
    expect(find.text(WelcomeScreen.verseLines), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(_Session.started, 1, reason: 'the session that began behind it goes on, it is not started again');

    // Nothing the account does afterwards brings it back.
    await auth.recheck();
    await step(tester);
    expect(find.byKey(const Key('welcome-enter')), findsNothing);
  });

  testWidgets('signed out while welcomed: the login screen, and the next code welcomes him again', (tester) async {
    await pump(tester);
    await askCode(tester, '0910000000');
    await tester.enterText(find.byKey(const Key('login-code')), '123456');
    await step(tester);
    expect(find.byKey(const Key('welcome-enter')), findsOneWidget);
    // Once the code screen has faded out (within it, the gate would bring the
    // same code screen back).
    await tester.pump(const Duration(milliseconds: 400));

    auth.onUnauthorized();
    await step(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('welcome-enter')), findsNothing);
    expect(find.byKey(const Key('login-phone')), findsOneWidget);

    await askCode(tester, '0910000000');
    await tester.enterText(find.byKey(const Key('login-code')), '123456');
    await step(tester);
    expect(find.byKey(const Key('welcome-enter')), findsOneWidget);
  });

  testWidgets('another code after a minute, or another number', (tester) async {
    await pump(tester);
    await askCode(tester, '0910000000');
    expect(find.byKey(const Key('login-resend')), findsNothing);
    await tester.pump(const Duration(seconds: 61));
    await tester.tap(find.byKey(const Key('login-resend')));
    await step(tester);
    expect(api.codesFor, hasLength(2));
    expect(find.text('إعادة الإرسال بعد 1:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('login-change')));
    await step(tester);
    expect(find.byKey(const Key('login-phone')), findsOneWidget);
    expect(find.byKey(const Key('login-code')), findsNothing);
  });

  testWidgets('a saved valid token skips login', (tester) async {
    await pump(tester, savedToken: 'saved');
    expect(find.text('HOME'), findsOneWidget);
    expect(find.byKey(const Key('welcome-enter')), findsNothing, reason: 'the welcome follows the code only');
  });

  testWidgets('a saved expired token goes to login', (tester) async {
    tokens = MemoryTokenStore();
    await pump(tester, savedToken: 'expired');
    // Simulate the server rejecting it on next launch.
    api.tokenValid = false;
    await auth.bootstrap();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  testWidgets('a 401 anywhere signs the user out', (tester) async {
    await pump(tester, savedToken: 'saved');
    auth.onUnauthorized();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  // Final review #6: offline launch with a saved session opens the app.
  testWidgets('offline launch with a saved session skips login', (tester) async {
    tokens = MemoryTokenStore();
    await tokens.write('saved');
    await tokens.writeMe(meJson);
    api = FakeAuthApi()..offline = true;
    auth = AuthStore(api, tokens);
    await cache.write({'owner': '1'});
    await tester.pumpWidget(app(auth, const AuthGate(signedIn: Scaffold(body: Text('HOME')))));
    await auth.bootstrap();
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(auth.me!.name, 'مدير');
    expect(cache.data, isNotNull);
  });

  // The account was stopped while the app was closed: the session, and with it
  // the tree, is never opened, and yet what it left on the device must go.
  testWidgets('a token refused at launch takes the private data with it', (tester) async {
    await cache.write({'owner': '1'});
    await cache.named('pack').write({'owner': '1'});
    await vault.named('pack').write({'owner': '1'});
    await cache.named('outbox_1').write({'ops': <Object>[]});
    await pump(tester, savedToken: 'saved', tokenValid: false);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
    expect(cache.data, isNull);
    expect(cache.named('pack').data, isNull);
    expect(vault.named('pack').data, isNull);
    expect(cache.named('outbox_1').data, isNotNull, reason: 'unsent work stays for when he signs in again');
  });

  testWidgets('a 401 forgets the saved token and profile', (tester) async {
    await pump(tester, savedToken: 'saved');
    auth.onUnauthorized();
    await tester.pumpAndSettle();
    expect(await tokens.read(), isNull);
    expect(await tokens.readMe(), isNull);
  });
}

/// Stands for the app's session: counts how often it is started.
class _Session extends StatefulWidget {
  const _Session();
  static int started = 0;

  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session> {
  @override
  void initState() {
    super.initState();
    _Session.started++;
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('HOME'));
}
