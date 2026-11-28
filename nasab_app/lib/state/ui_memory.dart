import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Remembers where the user stopped (tab, tree view, which names are open,
/// scroll position) so the app opens exactly there next time.
///
/// Off until [init] is called from `main()`, so widget tests are unaffected.
abstract final class UiMemory {
  static const _key = 'nasab_ui_v1';
  static SharedPreferences? _prefs;
  static Map<String, dynamic> _data = {};

  static bool get enabled => _prefs != null;

  static void init(SharedPreferences prefs) {
    _prefs = prefs;
    try {
      final raw = prefs.getString(_key);
      _data = raw == null ? {} : (jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      _data = {};
    }
  }

  /// Turns the memory off and forgets everything (tests).
  static void reset() {
    _prefs = null;
    _data = {};
  }

  static void _save() {
    final p = _prefs;
    if (p != null) p.setString(_key, jsonEncode(_data));
  }

  static String? getString(String k) => enabled ? _data[k] as String? : null;
  static int? getInt(String k) => enabled ? _data[k] as int? : null;
  static double? getDouble(String k) =>
      enabled ? (_data[k] as num?)?.toDouble() : null;

  static void setValue(String k, Object? v) {
    if (!enabled) return;
    if (v == null) {
      _data.remove(k);
    } else {
      _data[k] = v;
    }
    _save();
  }

  /// A set of «open» flags (names or sections that are expanded).
  static bool isOpen(String k) =>
      enabled && ((_data['open'] as List?)?.contains(k) ?? false);

  static void setOpen(String k, bool open) {
    if (!enabled) return;
    final list = {
      ...((_data['open'] as List?)?.cast<String>() ?? const <String>[]),
    };
    open ? list.add(k) : list.remove(k);
    _data['open'] = list.toList();
    _save();
  }

  /// The id chosen among brothers at a level of the branch tree.
  static int? selection(String k) =>
      enabled ? ((_data['sel'] as Map?)?[k] as int?) : null;

  static void setSelection(String k, int? id) {
    if (!enabled) return;
    final m = {
      ...((_data['sel'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{}),
    };
    id == null ? m.remove(k) : m[k] = id;
    _data['sel'] = m;
    _save();
  }
}
