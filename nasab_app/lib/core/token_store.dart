import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the Sanctum bearer token (and the last `/me` profile, so the app
/// can open offline) live between launches. [clear] forgets both.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<Map<String, dynamic>?> readMe();
  Future<void> writeMe(Map<String, dynamic> me);
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'nasab_token';
  static const _meKey = 'nasab_me';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<Map<String, dynamic>?> readMe() async {
    final raw = await _storage.read(key: _meKey);
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeMe(Map<String, dynamic> me) => _storage.write(key: _meKey, value: jsonEncode(me));

  @override
  Future<void> clear() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _meKey);
  }
}

/// For tests and previews.
class MemoryTokenStore implements TokenStore {
  String? _token;
  Map<String, dynamic>? _me;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async => _token = token;

  @override
  Future<Map<String, dynamic>?> readMe() async => _me;

  @override
  Future<void> writeMe(Map<String, dynamic> me) async => _me = me;

  @override
  Future<void> clear() async {
    _token = null;
    _me = null;
  }
}
