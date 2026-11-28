import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../data/repositories/snapshot_cache.dart';
import '../domain/genealogy.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/person.dart';

enum LoadState { loading, ready, error }

/// Simple outcome for UI writes that don't touch the tree.
class StoreResult {
  const StoreResult(this.ok, this.message);
  final bool ok;
  final String message;
}

/// The tree as the app sees it: a cached snapshot kept in sync with the
/// server by deltas (Design Decision D1). The server is the source of
/// truth; every write goes through [repo] and is followed by a sync.
class FamilyStore extends ChangeNotifier {
  FamilyStore({required this.repo, required this.cache});

  final FamilyRepository repo;
  final SnapshotCache cache;

  LoadState _state = LoadState.loading;
  String? _error;
  bool _offline = false;
  bool _syncing = false;
  DateTime? _syncedAt;
  int? _version;

  Map<int, Person> _persons = {};
  Map<int, Marriage> _marriages = {};
  List<FamilyEvent> _events = const [];
  Map<String, int> _locations = const {};
  int _pendingCount = 0;
  int? _selectedId;
  Genealogy? _genealogy;

  /// Account the cache belongs to ([Me.cacheOwner]); another account's
  /// cache (possibly unmasked) is never shown.
  String? _owner;

  LoadState get state => _state;
  String? get error => _error;
  bool get offline => _offline;
  bool get syncing => _syncing;
  DateTime? get syncedAt => _syncedAt;
  List<Person> get persons => List.unmodifiable(_persons.values);
  List<Marriage> get marriages => List.unmodifiable(_marriages.values);
  List<FamilyEvent> get events => _events;
  Map<String, int> get locations => _locations;

  /// Places actually recorded («غير محدد» is the server's bucket for none).
  int get knownPlaceCount => _locations.keys.where((k) => k != unknownPlace).length;
  static const unknownPlace = 'غير محدد';
  int get pendingCount => _pendingCount;
  Genealogy get genealogy => _genealogy ??= Genealogy(_persons.values.toList(), _marriages.values.toList());

  int get selectedId => _selectedId ?? (_persons.isEmpty ? 0 : _persons.keys.first);
  Person get selected => genealogy.byId(_selectedId) ?? _persons.values.first;

  /// Cache first (instant, offline-capable), then sync with the server.
  Future<void> start({int? preferredSelectedId, String? owner}) async {
    _owner = owner;
    var cached = await cache.read();
    if (cached != null && cached['owner'] != owner) {
      await cache.clear();
      cached = null;
    }
    if (cached != null) {
      _restore(cached);
      _state = LoadState.ready;
      notifyListeners();
    }
    _selectedId ??= preferredSelectedId;
    await refresh();
  }

  /// Delta sync (full snapshot when there is no base or the server says 410),
  /// plus events, places and the pending count.
  Future<void> refresh() async {
    _syncing = true;
    notifyListeners();
    try {
      await _syncTree();
      final results = await Future.wait([repo.events(), repo.locations(), repo.pendingCount()]);
      _events = results[0] as List<FamilyEvent>;
      _locations = results[1] as Map<String, int>;
      _pendingCount = results[2] as int;
      _offline = false;
      _error = null;
      _syncedAt = DateTime.now();
      _state = LoadState.ready;
      await _persist();
    } on ApiException catch (e) {
      if (_persons.isNotEmpty && e.isNetwork) {
        _offline = true;
      } else if (_persons.isEmpty) {
        _state = LoadState.error;
        _error = e.message;
      } else {
        _error = e.message;
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  Future<void> _syncTree() async {
    if (_version != null) {
      try {
        _applyDelta(await repo.changes(_version!));
        return;
      } on ApiException catch (e) {
        if (!e.isGone) rethrow;
      }
    }
    final snap = await repo.snapshot();
    _persons = {for (final p in snap.persons) p.id: p};
    _marriages = {for (final m in snap.marriages) m.id: m};
    _version = snap.version;
    _fixSelection(null);
    _genealogy = null;
  }

  void _applyDelta(TreeDelta d) {
    final removedFathers = {for (final id in d.deletedPersons) id: _persons[id]?.fatherId};
    for (final p in d.persons) {
      _persons[p.id] = p;
    }
    for (final m in d.marriages) {
      _marriages[m.id] = m;
    }
    for (final id in d.deletedPersons) {
      _persons.remove(id);
    }
    for (final id in d.deletedMarriages) {
      _marriages.remove(id);
    }
    _version = d.version;
    _fixSelection(removedFathers[_selectedId]);
    _genealogy = null;
  }

  /// A removed (e.g. merged) selection falls back to its father.
  void _fixSelection(int? fallback) {
    if (_selectedId != null && _persons.containsKey(_selectedId)) return;
    if (fallback != null && _persons.containsKey(fallback)) {
      _selectedId = fallback;
    } else if (_selectedId != null || _persons.isNotEmpty) {
      _selectedId = _persons.isEmpty ? null : _persons.keys.first;
    }
  }

  void select(int id) {
    if (!_persons.containsKey(id)) return;
    _selectedId = id;
    notifyListeners();
    _persist();
  }

  /// Logout: never leave another account's tree on the device.
  Future<void> clear() async {
    _persons = {};
    _marriages = {};
    _events = const [];
    _locations = const {};
    _version = null;
    _selectedId = null;
    _genealogy = null;
    _owner = null;
    _syncedAt = null;
    _offline = false;
    _pendingCount = 0;
    _state = LoadState.loading;
    await cache.clear();
    notifyListeners();
  }

  // ---- Writes: server first, then sync the tree. ----

  Future<WriteResult> createPerson(Map<String, dynamic> fields) async {
    final r = await repo.createPerson(fields);
    await _afterWrite(r);
    if (r is Applied) select(r.person.id);
    return r;
  }

  Future<WriteResult> updatePerson(Person original, Map<String, dynamic> changes) async {
    final r = await repo.updatePerson(original.id, changes, original.version);
    await _afterWrite(r);
    return r;
  }

  Future<Marriage> addMarriage(int fatherId, String wifeName, {required bool inside}) async {
    final m = await repo.addMarriage(fatherId, wifeName, inside: inside);
    _marriages[m.id] = m;
    _genealogy = null;
    notifyListeners();
    return m;
  }

  Future<void> _afterWrite(WriteResult r) async {
    if (r is Queued) {
      _pendingCount++;
      notifyListeners();
    }
    await refresh();
  }

  /// Runs [action] and syncs; returns its message or the server's error.
  Future<StoreResult> run(Future<String> Function() action) async {
    try {
      final msg = await action();
      await refresh();
      return StoreResult(true, msg);
    } on ApiException catch (e) {
      return StoreResult(false, e.message);
    }
  }

  // ---- Cache ----

  Future<void> _persist() async {
    if (_version == null) return;
    await cache.write({
      'owner': _owner,
      'version': _version,
      'selected_id': _selectedId,
      'synced_at': _syncedAt?.toIso8601String(),
      'persons': [for (final p in _persons.values) p.toApiLite()],
      'marriages': [for (final m in _marriages.values) m.toApi()],
    });
  }

  void _restore(Map<String, dynamic> j) {
    final persons = [for (final e in (j['persons'] as List? ?? const [])) Person.fromApi((e as Map).cast<String, dynamic>())];
    if (persons.isEmpty) return;
    _persons = {for (final p in persons) p.id: p};
    _marriages = {
      for (final e in (j['marriages'] as List? ?? const []))
        (e as Map)['id'] as int: Marriage.fromApi(e.cast<String, dynamic>()),
    };
    _version = j['version'] as int?;
    _selectedId = j['selected_id'] as int?;
    _syncedAt = j['synced_at'] == null ? null : DateTime.tryParse(j['synced_at'] as String);
    _genealogy = null;
  }
}
