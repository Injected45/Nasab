import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/auth_store.dart';
import 'login_screen.dart';
import 'splash_screen.dart';

/// Shows splash while the session is checked, then login or the app.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.signedIn});
  final Widget signedIn;

  @override
  Widget build(BuildContext context) {
    final status = context.select<AuthStore, AuthStatus>((a) => a.status);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (status) {
        AuthStatus.unknown => const SplashScreen(key: ValueKey('splash')),
        AuthStatus.signedOut => const LoginScreen(key: ValueKey('login')),
        AuthStatus.signedIn => KeyedSubtree(key: const ValueKey('app'), child: signedIn),
      },
    );
  }
}
