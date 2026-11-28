import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Last tree snapshot on the device, so the app opens offline and syncs
/// with deltas instead of re-downloading the whole tree.
abstract class SnapshotCache {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> data);
  Future<void> clear();

  /// A file on mobile/desktop; shared_preferences on the web.
  static Future<SnapshotCache> platformDefault() async {
    if (kIsWeb) return PrefsSnapshotCache(await SharedPreferences.getInstance());
    final dir = await getApplicationSupportDirectory();
    return FileSnapshotCache(File('${dir.path}${Platform.pathSeparator}tree_snapshot.json'));
  }
}

class FileSnapshotCache implements SnapshotCache {
  FileSnapshotCache(this.file);
  final File file;

  @override
  Future<Map<String, dynamic>?> read() async {
    try {
      if (!await file.exists()) return null;
      return (jsonDecode(await file.readAsString()) as Map).cast<String, dynamic>();
    } catch (_) {
      return null; // A corrupt cache just means a fresh download.
    }
  }

  @override
  Future<void> write(Map<String, dynamic> data) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

class PrefsSnapshotCache implements SnapshotCache {
  PrefsSnapshotCache(this.prefs);
  final SharedPreferences prefs;
  static const key = 'nasab_tree_cache_v2';

  @override
  Future<Map<String, dynamic>?> read() async {
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(Map<String, dynamic> data) => prefs.setString(key, jsonEncode(data));

  @override
  Future<void> clear() => prefs.remove(key);
}

class MemorySnapshotCache implements SnapshotCache {
  Map<String, dynamic>? data;

  @override
  Future<Map<String, dynamic>?> read() async => data == null ? null : jsonDecode(jsonEncode(data)) as Map<String, dynamic>;

  @override
  Future<void> write(Map<String, dynamic> d) async => data = jsonDecode(jsonEncode(d)) as Map<String, dynamic>;

  @override
  Future<void> clear() async => data = null;
}
