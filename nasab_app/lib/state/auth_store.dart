import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../core/token_store.dart';
import '../data/api/auth_api.dart';
import '../domain/phone.dart';
import '../models/me.dart';

export '../data/api/auth_api.dart' show CodeSent;

enum AuthStatus { unknown, signedOut, signedIn }

/// Session state: who is signed in, and whether the stored token is valid.
class AuthStore extends ChangeNotifier {
  AuthStore(this._api, this._tokens);

  final AuthApi _api;
  final TokenStore _tokens;

  static const _devPhone = String.fromEnvironment('DEV_PHONE');
  static const _devPassword = String.fromEnvironment('DEV_PASSWORD');

  AuthStatus _status = AuthStatus.unknown;
  Me? _me;
  bool _busy = false;

  AuthStatus get status => _status;
  Me? get me => _me;
  bool get busy => _busy;

  /// On launch: a stored token is checked against `/me`. With a saved profile
  /// the app opens at once and the check runs behind it, so a dead or missing
  /// connection never holds the splash; only a 401 signs out.
  Future<void> bootstrap() async {
    final token = await _tokens.read();
    if (token == null) {
      // Debug runs only (run_emulator.bat passes dev_login.json): sign in by
      // itself so the emulator never stops at the login screen. Release builds
      // never do this; a failed attempt just shows the login screen.
      if (kDebugMode && _devPhone.isNotEmpty && _devPassword.isNotEmpty) {
        if (await login(_devPhone, _devPassword) == null) return;
      }
      _set(AuthStatus.signedOut, null);
      return;
    }
    final saved = await _savedMe();
    if (saved != null) _set(AuthStatus.signedIn, saved);
    try {
      final me = await _api.me();
      // Signed out, or in as someone else, while this was on its way.
      if (await _tokens.read() != token) return;
      await _tokens.writeMe(me.toJson());
      _set(AuthStatus.signedIn, me);
    } on ApiException catch (e) {
      if (e.status == 401) {
        if (await _tokens.read() == token) await _tokens.clear();
        if (_status != AuthStatus.signedOut) _set(AuthStatus.signedOut, null);
      } else if (saved == null) {
        _set(AuthStatus.signedOut, null);
      }
    }
  }

  Future<Me?> _savedMe() async {
    final saved = await _tokens.readMe();
    try {
      return saved == null ? null : Me.fromJson(saved);
    } catch (_) {
      return null; // A profile saved by another version: ask the server.
    }
  }

  /// Asks for a code on WhatsApp. Returns where it went, or throws
  /// [ApiException] with the server's message («هذا الرقم غير مسجل…»).
  Future<CodeSent> requestCode(String phone) => _working(() => _api.requestCode(normalizePhone(phone) ?? phone.trim()));

  /// Signs in with the code. Returns an Arabic error message, or null.
  Future<String?> verify(String phone, String code) =>
      _signIn(() => _api.verify(normalizePhone(phone) ?? phone.trim(), code.trim()));

  /// By password: the debug auto-login only. Returns an Arabic error message, or null.
  Future<String?> login(String phone, String password) => _signIn(() => _api.login(phone.trim(), password));

  Future<String?> _signIn(Future<(String, Me)> Function() ask) async {
    try {
      final (token, me) = await _working(ask);
      await _tokens.write(token);
      await _tokens.writeMe(me.toJson());
      _set(AuthStatus.signedIn, me);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<T> _working<T>(Future<T> Function() ask) async {
    _busy = true;
    notifyListeners();
    try {
      return await ask();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    try {
      await _api.logout();
    } on ApiException {
      // Signing out locally is what matters.
    }
    await _tokens.clear();
    _set(AuthStatus.signedOut, null);
  }


  /// Reads `/me` again while signed in: the administration may have given this
  /// account another role or another part of the tree. That no longer signs
  /// it out (owner, 2026-12-22): the session takes the new account and the
  /// tree is read again under it ([SessionScope]). No connection leaves things
  /// as they are; a 401 signs out through the client, as everywhere.
  Future<void> recheck() async {
    final token = await _tokens.read();
    if (token == null || _status != AuthStatus.signedIn) return;
    try {
      final me = await _api.me();
      // Signed out, or in as someone else, while this was on its way.
      if (await _tokens.read() != token || _status != AuthStatus.signedIn) return;
      if (jsonEncode(me.toJson()) == jsonEncode(_me?.toJson())) return;
      await _tokens.writeMe(me.toJson());
      _set(AuthStatus.signedIn, me);
    } on ApiException {
      // Asked again by the next sync that reaches the server.
    }
  }

  /// Called by ApiClient on any 401.
  void onUnauthorized() {
    // The token is dead: forget it and the saved profile.
    _tokens.clear();
    if (_status == AuthStatus.signedOut) return;
    _set(AuthStatus.signedOut, null);
  }

  void _set(AuthStatus status, Me? me) {
    _status = status;
    _me = me;
    notifyListeners();
  }
}
