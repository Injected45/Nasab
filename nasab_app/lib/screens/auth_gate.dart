import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../chat/chat_store.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import 'login_screen.dart';
import 'splash_screen.dart';
import 'welcome_screen.dart';

/// Shows splash while the session is checked, then login or the app.
///
/// Signed out for any reason (by choice, a 401, a token refused at launch
/// before the app was even shown) must leave nothing of the account's tree,
/// phones and pictures in memory or on the device, so it is done here, above
/// both. The writes not sent yet stay (see [FamilyStore.clear]).
///
/// Signed in just now with the code, the account is first welcomed
/// ([WelcomeScreen], owner 2026-12-22) while the app already reads the tree
/// behind it; and so is he each time the app opens with his saved session
/// (owner, 2026-12-23). Not when he comes back to it from another app, nor
/// when the session is checked again.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.signedIn});
  final Widget signedIn;

  /// The welcome at every opening of the app. Tests of anything else open the
  /// app without it (test/flutter_test_config.dart).
  @visibleForTesting
  static bool welcomeAtLaunch = true;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final AuthStore _auth = context.read<AuthStore>();
  AuthStatus? _seen;
  bool _welcome = false;

  void _onAuth() {
    final status = _auth.status;
    if (status == AuthStatus.signedOut && _seen != status) {
      context.read<FamilyStore>().clear();
      context.read<ChatStore?>()?.clear(); // absent in tests of the gate alone
    }
    // From the code screen, or (at launch) from nothing seen yet.
    final arrived =
        _seen == AuthStatus.signedOut || (AuthGate.welcomeAtLaunch && _seen != AuthStatus.signedIn);
    final welcome = status == AuthStatus.signedIn && (_welcome || arrived);
    _seen = status;
    if (welcome == _welcome || !mounted) return;
    // The code's field would keep the keyboard up over the welcome.
    if (welcome) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _welcome = welcome);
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
        // The app keeps its place when the welcome goes, or its session would
        // start again.
        AuthStatus.signedIn => Stack(
          key: const ValueKey('app'),
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(excluding: _welcome, child: widget.signedIn),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: _welcome
                  ? WelcomeScreen(key: const ValueKey('welcome'), onEnter: () => setState(() => _welcome = false))
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      },
    );
  }
}
