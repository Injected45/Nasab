import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../chat/chat_store.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import 'login_screen.dart';
import 'splash_screen.dart';

/// Shows splash while the session is checked, then login or the app.
///
/// Signed out for any reason (by choice, a 401, a token refused at launch
/// before the app was even shown) must leave nothing of the account's tree,
/// phones and pictures in memory or on the device, so it is done here, above
/// both. The writes not sent yet stay (see [FamilyStore.clear]).
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.signedIn});
  final Widget signedIn;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final AuthStore _auth = context.read<AuthStore>();
  AuthStatus? _seen;

  void _onAuth() {
    final status = _auth.status;
    if (status == AuthStatus.signedOut && _seen != status) {
      context.read<FamilyStore>().clear();
      context.read<ChatStore?>()?.clear(); // absent in tests of the gate alone
    }
    _seen = status;
  }

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuth);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onAuth();
    });
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = context.select<AuthStore, AuthStatus>((a) => a.status);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (status) {
        AuthStatus.unknown => const SplashScreen(key: ValueKey('splash')),
        AuthStatus.signedOut => const LoginScreen(key: ValueKey('login')),
        AuthStatus.signedIn => KeyedSubtree(key: const ValueKey('app'), child: widget.signedIn),
      },
    );
  }
}
