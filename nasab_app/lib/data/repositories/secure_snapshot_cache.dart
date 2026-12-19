import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'snapshot_cache.dart';

/// A [SnapshotCache] in the device's secure storage (encrypted, with the key
/// held by the system): phones, national ids, accounts and the private values
/// of writes that wait to be sent. For small data only; the tree is in a file.
///
/// A browser has no such place (its key lies beside the data), and the page
/// needs the connection to open anyway. There only the unsent values are kept,
/// so that they are not lost; the rest is read from the server every time.
class SecureSnapshotCache implements SnapshotCache {
  SecureSnapshotCache([FlutterSecureStorage? storage, this.key = 'nasab_vault'])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final String key;

  @override
  SnapshotCache named(String name) =>
      kIsWeb && name == 'pack' ? MemorySnapshotCache() : SecureSnapshotCache(_storage, 'nasab_vault_$name');

  @override
  Future<Map<String, dynamic>?> read() async {
    final raw = await _storage.read(key: key);
    return raw == null ? null : (jsonDecode(raw) as Map).cast<String, dynamic>();
  }

  @override
  Future<void> write(Map<String, dynamic> data) => _storage.write(key: key, value: jsonEncode(data));

  @override
  Future<void> clear() => _storage.delete(key: key);
}
