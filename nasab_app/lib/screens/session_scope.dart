import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/me.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/logo.dart';
import 'splash_screen.dart';

/// Starts the tree sync for the signed-in account and shows the app once
/// a tree is available (cached or downloaded).
class SessionScope extends StatefulWidget {
  const SessionScope({super.key, required this.child});
  final Widget child;

  @override
  State<SessionScope> createState() => _SessionScopeState();
}

class _SessionScopeState extends State<SessionScope> {
  late final FamilyStore _store;
  late final AuthStore _auth;

  /// The account the tree was loaded for.
  Me? _me;

  /// Coming back to an app left in the background syncs again, so the tree is
  /// current and the server knows the app was opened.
  late final _lifecycle = AppLifecycleListener(
    onResume: _onResume,
    onStateChange: (s) => _inFront = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive,
  );
  bool _inFront = true;

  /// How often a lost connection is tried again while the app is in use. Asking
  /// the server itself also covers a Wi-Fi that is on but leads nowhere.
  static const _retryEvery = Duration(seconds: 15);
  late final Timer _retry;

  bool get _needsConnection => _store.offline || _store.canSendUnsent || _store.state == LoadState.error;

  void _onResume() {
    final last = _store.syncedAt;
    final stale = last == null || DateTime.now().difference(last) > const Duration(minutes: 5);
    if (!_store.syncing && (_needsConnection || (_store.state == LoadState.ready && stale))) _store.refresh();
  }

  void _start(Me? me) {
    _me = me;
    _store.attachMe(me);
    _store.start(preferredSelectedId: me?.linkedPersonId, owner: me?.cacheOwner);
  }

  /// The app opens with the saved profile; the server's answer comes after.
  Future<void> _onAuth() async {
    final me = _auth.me;
    if (me == null || identical(me, _me) || _me == null) return;
    if (me.cacheOwner == _me!.cacheOwner) {
      _me = me;
      _store.attachMe(me);
      return;
    }
    // Another role sees another tree: nothing of the old one may stay.
    _me = me;
    await _store.clear();
    if (mounted) _start(me);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // start listening
    _store = context.read<FamilyStore>();
    _auth = context.read<AuthStore>()..addListener(_onAuth);
    _retry = Timer.periodic(_retryEvery, (_) {
      if (_inFront && _needsConnection && !_store.syncing) _store.refresh(quiet: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start(_auth.me);
    });
  }

  /// Leaving the session for any reason (logout, 401, deactivation) must
  /// not leave this account's tree in memory or on disk.
  @override
  void dispose() {
    _retry.cancel();
    _auth.removeListener(_onAuth);
    _lifecycle.dispose();
    final store = _store;
    WidgetsBinding.instance.addPostFrameCallback((_) => store.clear());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    return switch (store.state) {
      LoadState.ready => widget.child,
      LoadState.loading => const SplashScreen(message: 'جارٍ تحميل الشجرة…'),
      LoadState.error => _LoadError(message: store.error ?? 'تعذر تحميل الشجرة.', onRetry: store.refresh),
    };
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const NasabLogo(size: 80),
                const SizedBox(height: 18),
                const Icon(Icons.cloud_off_rounded, color: AppColors.gold400, size: 36),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                const SizedBox(height: 18),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.gold500, foregroundColor: AppColors.emerald950),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة'),
                ),
                TextButton(
                  onPressed: () => context.read<AuthStore>().logout(),
                  child: const Text('تسجيل الخروج', style: TextStyle(color: Color(0xFFD6EBE2))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
