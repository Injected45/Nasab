import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/auth_store.dart';
import 'chat_store.dart';

/// Keeps the chat of the signed-in account going while the app is open: it
/// opens his chat, and counts what waits every few seconds (the bell, the
/// sound, the count on the tab) and at once when the app comes back.
class ChatSession extends StatefulWidget {
  const ChatSession({super.key, required this.child});
  final Widget child;

  @override
  State<ChatSession> createState() => _ChatSessionState();
}

class _ChatSessionState extends State<ChatSession> {
  late final ChatStore _chat = context.read<ChatStore>();
  late final AuthStore _auth = context.read<AuthStore>();

  late final _lifecycle = AppLifecycleListener(
    onResume: _tick,
    onStateChange: (s) => _inFront = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive,
  );
  bool _inFront = true;

  static const _every = Duration(seconds: 6);
  late final Timer _bell;

  void _onAuth() => unawaited(_chat.attach(_auth.me));

  void _tick() {
    if (_inFront) unawaited(_chat.poll());
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // start listening
    _auth.addListener(_onAuth);
    _bell = Timer.periodic(_every, (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onAuth();
    });
  }

  @override
  void dispose() {
    _bell.cancel();
    _auth.removeListener(_onAuth);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
