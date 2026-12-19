import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/screens/auth_gate.dart';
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

  Future<void> pump(WidgetTester tester, {String? savedToken, bool tokenValid = true}) async {
    tokens = MemoryTokenStore();
    if (savedToken != null) await tokens.write(savedToken);
    api = FakeAuthApi()..tokenValid = tokenValid;
    auth = AuthStore(api, tokens);
    await tester.pumpWidget(
      app(
        auth,
        const Directionality(
          textDirection: TextDirection.rtl,
          child: AuthGate(signedIn: Scaffold(body: Text('HOME'))),
        ),
      ),
    );
    await auth.bootstrap();
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, String password) async {
    await tester.enterText(find.byKey(const Key('login-phone')), '+218910000000');
    await tester.enterText(find.byKey(const Key('login-password')), password);
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
  }

  testWidgets('no token → login screen', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  testWidgets('empty fields are rejected before calling the server', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
    expect(find.text('يرجى إدخال رقم الهاتف.'), findsOneWidget);
  });

  testWidgets('wrong password shows the server message', (tester) async {
    await pump(tester);
    await signIn(tester, 'bad');
    expect(find.text('بيانات الدخول غير صحيحة.'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
  });

  testWidgets('successful login stores the token and opens the app', (tester) async {
    await pump(tester);
    await signIn(tester, 'password');
    expect(find.text('HOME'), findsOneWidget);
    expect(await tokens.read(), 't1');
    expect(auth.me!.roleLabel, 'الإدارة العليا');
    expect(auth.me!.capabilities.merge, isTrue);
  });

  testWidgets('a saved valid token skips login', (tester) async {
    await pump(tester, savedToken: 'saved');
    expect(find.text('HOME'), findsOneWidget);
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
