import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/screens/auth_gate.dart';
import 'package:nasab_app/state/auth_store.dart';
import 'package:nasab_app/theme/app_theme.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_auth_api.dart';

void main() {
  setUp(() => AppTheme.useGoogleFonts = false);

  late AuthStore auth;
  late MemoryTokenStore tokens;
  late FakeAuthApi api;

  Future<void> pump(WidgetTester tester, {String? savedToken}) async {
    tokens = MemoryTokenStore();
    if (savedToken != null) await tokens.write(savedToken);
    api = FakeAuthApi();
    auth = AuthStore(api, tokens);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: AuthGate(signedIn: Scaffold(body: Text('HOME'))),
          ),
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
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AuthGate(signedIn: Scaffold(body: Text('HOME'))),
        ),
      ),
    );
    await auth.bootstrap();
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(auth.me!.name, 'مدير');
  });

  testWidgets('a 401 forgets the saved token and profile', (tester) async {
    await pump(tester, savedToken: 'saved');
    auth.onUnauthorized();
    await tester.pumpAndSettle();
    expect(await tokens.read(), isNull);
    expect(await tokens.readMe(), isNull);
  });
}
