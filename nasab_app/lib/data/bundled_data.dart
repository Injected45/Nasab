import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/person.dart';

/// The family tree that ships inside the app: `data/prophet_family.json`.
///
/// It is the app's first data. A fresh install starts from it, and when an update
/// brings a different version of that file the phone moves to the new tree (the
/// tree that was on the phone is kept aside first, see [adopt]).
class BundledData {
  const BundledData({
    required this.persons,
    required this.marriages,
    required this.events,
    required this.selectedId,
    required this.version,
  });

  static const assetPath = 'data/prophet_family.json';
  static const versionKey = 'nasab_data_version';
  static const backupKey = 'nasab_state_backup';

  final List<Person> persons;
  final List<Marriage> marriages;
  final List<FamilyEvent> events;
  final int selectedId;

  /// A fingerprint of the file's text: it changes whenever the file does.
  final String version;

  /// Null when the file is missing or unreadable (the app then keeps its built-in
  /// sample data instead of failing to start).
  static Future<BundledData?> load() async {
    try {
      return parse(await rootBundle.loadString(assetPath));
    } catch (_) {
      return null;
    }
  }

  static BundledData parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        ((j[k] as List?) ?? const [])
            .map((e) => f(e as Map<String, dynamic>))
            .toList();
    return BundledData(
      persons: list('persons', Person.fromJson),
      marriages: list('marriages', Marriage.fromJson),
      events: list('events', FamilyEvent.fromJson),
      selectedId: (j['selectedId'] as int?) ?? 0,
      version: fingerprint(raw),
    );
  }

  /// FNV-1a over the text, written out in hex.
  static String fingerprint(String raw) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(raw)) {
      h ^= b;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toUnsigned(64).toRadixString(16);
  }

  /// Makes the phone use this tree. When the phone holds a tree saved under an
  /// older version of the file, it is moved to [backupKey] (so nothing is lost)
  /// and dropped, so the store starts from the bundled data. Returns true when
  /// the saved tree was replaced.
  Future<bool> adopt(SharedPreferences prefs) async {
    final seen = prefs.getString(versionKey);
    if (seen == version) return false;
    var replaced = false;
    final saved = prefs.getString('nasab_state_v1');
    if (saved != null) {
      await prefs.setString(backupKey, saved);
      await prefs.remove('nasab_state_v1');
      replaced = true;
    }
    await prefs.setString(versionKey, version);
    return replaced;
  }
}
