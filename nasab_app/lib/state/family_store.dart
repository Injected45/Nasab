import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../data/repositories/snapshot_cache.dart';
import '../domain/genealogy.dart';
import '../models/app_role.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/me.dart';
import '../models/person.dart';
import '../models/stage.dart';

enum LoadState { loading, ready, error }

/// Outcome of a UI action: success flag and the Arabic message to show.
class StoreResult {
  const StoreResult(this.ok, this.message, {this.queued = false});
  final bool ok;
  final String message;

  /// The change was sent for central review instead of being applied.
  final bool queued;
}

/// The tree as the app sees it: a cached snapshot kept in sync with the
/// server by deltas. The server is the source of truth and enforces every
/// permission; writes go through [repo] and are followed by a sync.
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
  bool _hideSensitiveForMembers = true;
  int? _selectedId;
  bool _pinned = false;
  Genealogy? _genealogy;
  Me? _me;

  /// Account the cache belongs to ([Me.cacheOwner]); another account's
  /// cache (possibly unmasked) is never shown.
  String? _owner;

  /// Layout of the cache file. A device that holds an older layout has rows
  /// without some fields (2 added the biography, the places and the source),
  /// and a delta only re-sends rows that changed, so those rows would stay
  /// incomplete for good. Raise this whenever the fields of a snapshot row
  /// change: the next start shows the old rows at once, then reloads the
  /// whole tree.
  static const cacheFormat = 2;
  bool _needsFullReload = false;

  LoadState get state => _state;
  String? get error => _error;
  bool get offline => _offline;
  bool get syncing => _syncing;
  DateTime? get syncedAt => _syncedAt;
  List<Person> get persons => List.unmodifiable(_persons.values);
  List<Marriage> get marriages => List.unmodifiable(_marriages.values);
  List<FamilyEvent> get events => _events;
  Map<String, int> get locations => _locations;
  int get pendingCount => _pendingCount;
  bool get isEmpty => _persons.isEmpty;
  Genealogy get genealogy =>
      _genealogy ??= Genealogy(_persons.values.toList(), _marriages.values.toList());

  /// Places actually recorded («غير محدد» is the server's bucket for none).
  int get knownPlaceCount => _locations.keys.where((k) => k != unknownPlace).length;
  static const unknownPlace = 'غير محدد';

  /// The signed-in account (set by the session); drives UI hints only.
  Me? get me => _me;
  AppRole get role => _me?.role ?? AppRole.member;
  int? get branchRootId => _me?.branchRootPersonId;
  bool get hideSensitiveForMembers => _hideSensitiveForMembers;

  /// Whether private fields are visible to this viewer. The server already
  /// strips what may not be seen; this only picks the right placeholder.
  bool get showSensitive =>
      (_me?.capabilities.viewSensitive ?? false) || !_hideSensitiveForMembers;

  int get selectedId => _selectedId ?? (_persons.isEmpty ? 0 : _persons.keys.first);
  Person? get selected =>
      genealogy.byId(_selectedId) ?? (_persons.isEmpty ? null : _persons.values.first);

  /// Whether [id] is the person the user explicitly pinned.
  bool isPinned(int id) => _pinned && _selectedId == id;

  void attachMe(Me? me) {
    _me = me;
    notifyListeners();
  }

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
      _needsFullReload = cached['format'] != cacheFormat;
      _state = LoadState.ready;
      notifyListeners();
    }
    _selectedId ??= preferredSelectedId;
    await refresh();
  }

  /// Delta sync (full snapshot when there is no base or the server says 410),
  /// plus events, places, pending count and the privacy setting.
  Future<void> refresh() async {
    _syncing = true;
    notifyListeners();
    try {
      await _syncTree();
      final results = await Future.wait([
        repo.events(),
        repo.locations(),
        repo.pendingCount(),
        repo.hideSensitiveForMembers(),
      ]);
      _events = results[0] as List<FamilyEvent>;
      _locations = results[1] as Map<String, int>;
      _pendingCount = results[2] as int;
      _hideSensitiveForMembers = results[3] as bool;
      _offline = false;
      _error = null;
      _syncedAt = DateTime.now();
      _state = LoadState.ready;
      await _persist();
    } on ApiException catch (e) {
      if (_persons.isNotEmpty && e.isNetwork) {
        _offline = true;
      } else if (_version == null) {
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
    if (_version != null && !_needsFullReload) {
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
    _needsFullReload = false;
    _fixSelection(null);
    _genealogy = null;
  }

  void _applyDelta(TreeDelta d) {
    final current = _selectedId == null ? null : _persons[_selectedId];
    final fallback = current?.fatherId ?? current?.motherId;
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
    _fixSelection(fallback);
    _genealogy = null;
  }

  /// A removed (merged or deleted) selection falls back to a parent.
  void _fixSelection(int? fallback) {
    if (_selectedId != null && _persons.containsKey(_selectedId)) return;
    if (fallback != null && _persons.containsKey(fallback)) {
      _selectedId = fallback;
    } else if (_selectedId != null || _persons.isNotEmpty) {
      _selectedId = _persons.isEmpty ? null : _persons.keys.first;
      _pinned = false;
    }
  }

  /// Selects [id]; [pin] marks it as the user's explicit choice.
  void select(int id, {bool pin = false}) {
    if (!_persons.containsKey(id)) return;
    _selectedId = id;
    _pinned = pin;
    notifyListeners();
    _persist();
  }

  void unselect() {
    _pinned = false;
    notifyListeners();
    _persist();
  }

  /// Ids of [id] and every descendant beneath it (through fathers, and
  /// through mothers for children recorded under their mother alone).
  Set<int> branchIds(int id) {
    final ids = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final p in _persons.values) {
        final under = (p.fatherId != null && ids.contains(p.fatherId)) ||
            (p.fatherId == null && p.motherId != null && ids.contains(p.motherId));
        if (under && ids.add(p.id)) grew = true;
      }
    }
    return ids;
  }

  /// Logout: never leave another account's tree on the device.
  Future<void> clear() async {
    _persons = {};
    _marriages = {};
    _events = const [];
    _locations = const {};
    _version = null;
    _needsFullReload = false;
    _selectedId = null;
    _pinned = false;
    _genealogy = null;
    _owner = null;
    _me = null;
    _syncedAt = null;
    _offline = false;
    _pendingCount = 0;
    _state = LoadState.loading;
    await cache.clear();
    notifyListeners();
  }

  // ---- Writes: server first, then sync the tree. ----

  /// A child entered under a woman is recorded under his mother, never
  /// with her as «father» (the server enforces the same rule).
  Person _parentFix(Person p) {
    final parent = genealogy.byId(p.fatherId);
    if (parent == null || parent.gender != Gender.female) return p;
    return p.copyWith(fatherId: null, motherId: parent.id, marriageId: null);
  }

  Future<StoreResult> _write(
    Future<WriteResult> Function() call, {
    bool selectNew = false,
  }) async {
    try {
      final r = await call();
      if (r is Queued) _pendingCount++;
      await refresh();
      if (selectNew && r is Applied) select(r.person.id);
      return StoreResult(true, r.message, queued: r is Queued);
    } on ApiException catch (e) {
      return StoreResult(
        false,
        e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message,
      );
    }
  }

  /// Adds [draft] (its id is ignored), directly or as a proposal. The new
  /// person becomes the selected one unless [selectNew] is false (the family
  /// editor adds several children in a row and must not move the selection).
  Future<StoreResult> addPerson(Person draft, {bool selectNew = true}) {
    draft = _parentFix(draft);
    if (draft.firstName.trim().isEmpty) {
      return Future.value(const StoreResult(false, 'يرجى إدخال الاسم الأول.'));
    }
    final fields = {
      for (final e in draft.copyWith(firstName: draft.firstName.trim()).toApiFields().entries)
        if (e.value != null) e.key: e.value,
    };
    return _write(() => repo.createPerson(fields), selectNew: selectNew);
  }

  /// Saves the fields of [edited] that differ from [original] (a record
  /// from the server, carrying its version and masked fields).
  Future<StoreResult> updatePerson(Person original, Person edited) {
    final changes = original.changedFields(_parentFix(edited));
    if (changes.isEmpty) {
      return Future.value(const StoreResult(true, 'لا توجد تغييرات للحفظ.'));
    }
    return _write(() => repo.updatePerson(original.id, changes, original.version));
  }

  /// Sets who is alive and who is deceased (the family card's mourning ribbon
  /// follows it): one write per changed person, then one sync. Members' changes
  /// go for review like any other edit.
  Future<StoreResult> setAlive(Map<int, bool> alive) async {
    var applied = 0, queued = 0;
    String? error;
    for (final e in alive.entries) {
      final p = genealogy.byId(e.key);
      if (p == null || p.isAlive == e.value) continue;
      try {
        final r = await repo.updatePerson(p.id, {'is_alive': e.value}, p.version);
        if (r is Queued) {
          queued++;
          _pendingCount++;
        } else {
          applied++;
        }
      } on ApiException catch (x) {
        error ??= '${p.firstName}: ${x.fieldErrors.values.firstOrNull?.firstOrNull ?? x.message}';
      }
    }
    if (applied + queued > 0) await refresh();
    if (error != null) return StoreResult(false, error);
    if (queued > 0) return StoreResult(true, 'أُرسلت التعديلات للمراجعة ($queued).', queued: true);
    return StoreResult(true, applied == 0 ? 'لا توجد تغييرات للحفظ.' : 'تم حفظ الحالة ($applied).');
  }

  /// Like [updatePerson] but throws [ApiException] (field errors, 409) so a
  /// form can show them in place.
  Future<WriteResult> savePersonChanges(Person original, Map<String, dynamic> changes) async {
    final r = await repo.updatePerson(original.id, changes, original.version);
    if (r is Queued) _pendingCount++;
    await refresh();
    return r;
  }

  /// Like [addPerson] but throws [ApiException] for in-form errors.
  Future<WriteResult> createPersonOrThrow(Person draft) async {
    draft = _parentFix(draft);
    final fields = {
      for (final e in draft.copyWith(firstName: draft.firstName.trim()).toApiFields().entries)
        if (e.value != null) e.key: e.value,
    };
    final r = await repo.createPerson(fields);
    if (r is Queued) _pendingCount++;
    await refresh();
    if (r is Applied) select(r.person.id);
    return r;
  }

  /// Adds a new father above [childId] (who has none). Super admin only.
  Future<StoreResult> addFatherOf(int childId, String name, {String? nickname}) {
    if (name.trim().isEmpty) {
      return Future.value(const StoreResult(false, 'يرجى إدخال الاسم.'));
    }
    return _write(
      () => repo.addFatherOf(childId, name.trim(), nickname: nickname),
      selectNew: true,
    );
  }

  /// Deletes [id] with its whole branch. Super admin only.
  Future<StoreResult> deletePerson(int id) async {
    try {
      final message = await repo.deletePerson(id);
      await refresh();
      return StoreResult(true, message);
    } on ApiException catch (e) {
      return StoreResult(false, e.message);
    }
  }

  Future<Marriage> addMarriage({
    required int husbandId,
    required String wifeName,
    required String originType,
    int? wifeId,
  }) async {
    final m = await repo.addMarriage(
      husbandId,
      wifeName,
      inside: originType == Marriage.insideLabel,
      wifeId: wifeId,
    );
    _marriages[m.id] = m;
    _genealogy = null;
    notifyListeners();
    return m;
  }

  /// Saves [bio] as [id]'s biography (a wife's notes: shown on her page and in
  /// the family editor, never on the tree's boxes or the family card).
  Future<StoreResult> setBio(int id, String bio) {
    final p = genealogy.byId(id);
    if (p == null) return Future.value(const StoreResult(false, 'هذا السجل لم يعد موجوداً.'));
    final text = bio.trim();
    if ((p.bio ?? '').trim() == text) {
      return Future.value(const StoreResult(true, 'لا توجد تغييرات للحفظ.'));
    }
    return _write(() => repo.updatePerson(id, {'bio': text.isEmpty ? null : text}, p.version));
  }

  /// Renames the wife of [m]. A record made from her name (one with no
  /// parents, still bearing the old name) is renamed with it; a woman of the
  /// family linked to her own record keeps her record's name.
  Future<StoreResult> renameWife(Marriage m, String name) async {
    final text = name.trim();
    if (text.isEmpty) return const StoreResult(false, 'يرجى إدخال اسم الزوجة.');
    if (text == m.wifeName) return const StoreResult(true, 'لا توجد تغييرات للحفظ.');
    try {
      final w = genealogy.byId(m.wifeId);
      _putMarriage(await repo.updateMarriage(m.id, {'wife_name': text}, m.version));
      if (w != null && w.fatherId == null && w.motherId == null && w.firstName == m.wifeName) {
        await repo.updatePerson(w.id, {'first_name': text}, w.version);
      }
      await refresh();
      return StoreResult(true, 'تم تعديل اسم الزوجة إلى «$text».');
    } on ApiException catch (e) {
      await refresh();
      return StoreResult(false, e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message);
    }
  }

  /// Links the wife of [m] (recorded by name only) to her own record [wifeId]
  /// in the tree, so she carries her own alive/deceased status.
  Future<StoreResult> linkWife(Marriage m, int wifeId) async {
    try {
      _putMarriage(await repo.updateMarriage(m.id, {'wife_id': wifeId}, m.version));
      await refresh();
      return const StoreResult(true, 'تم ربط الزوجة بسجلها.');
    } on ApiException catch (e) {
      return StoreResult(false, e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message);
    }
  }

  /// Gives the wife of [m] (recorded by name only) a record of her own: a woman
  /// with no parents in the tree, as the server allows for an outside wife
  /// (super admin only, like any person with no parent), then links it.
  Future<StoreResult> createWifeRecord(Marriage m, {required bool alive}) async {
    try {
      final husband = genealogy.byId(m.husbandId);
      final draft = Person(
        id: 0,
        firstName: m.wifeName.trim(),
        gender: Gender.female,
        isAlive: alive,
        verification: Verification.documented,
        verificationSource: 'إضافة عبر التطبيق',
        stage: husband?.stage ?? kFirstStage,
      );
      final r = await repo.createPerson({
        for (final e in draft.toApiFields().entries)
          if (e.value != null) e.key: e.value,
      });
      if (r is! Applied) {
        if (r is Queued) _pendingCount++;
        await refresh();
        return StoreResult(true, r.message, queued: r is Queued);
      }
      _putMarriage(await repo.updateMarriage(m.id, {'wife_id': r.person.id}, m.version));
      await refresh();
      return StoreResult(true, 'تم تسجيل «${m.wifeName}» ${alive ? 'على قيد الحياة' : 'متوفاة'}.');
    } on ApiException catch (e) {
      return StoreResult(false, e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message);
    }
  }

  /// Records [kids] (children of the husband of marriage [marriageId]) as born
  /// of that marriage: one write per child, then one sync.
  Future<StoreResult> assignToMarriage(Iterable<Person> kids, int marriageId) async {
    var applied = 0, queued = 0;
    String? error;
    for (final k in kids) {
      final p = genealogy.byId(k.id);
      if (p == null || p.marriageId == marriageId) continue;
      try {
        final r = await repo.updatePerson(p.id, {'marriage_id': marriageId}, p.version);
        if (r is Queued) {
          queued++;
          _pendingCount++;
        } else {
          applied++;
        }
      } on ApiException catch (x) {
        error ??= '${p.firstName}: ${x.fieldErrors.values.firstOrNull?.firstOrNull ?? x.message}';
      }
    }
    if (applied + queued > 0) await refresh();
    if (error != null) return StoreResult(false, error);
    if (queued > 0) return StoreResult(true, 'أُرسلت التعديلات للمراجعة ($queued).', queued: true);
    return StoreResult(true, applied == 0 ? 'لا توجد تغييرات للحفظ.' : 'تم ربط الأبناء بأمهم ($applied).');
  }

  void _putMarriage(Marriage m) {
    _marriages[m.id] = m;
    _genealogy = null;
    notifyListeners();
  }

  Future<StoreResult> postEvent({
    required EventType type,
    required String title,
    String details = '',
    DateTime? date,
  }) => run(() async {
    await repo.postEvent(type: type, title: title, details: details, date: date);
    return 'تم إرسال إشعار لأعضاء العائلة.';
  });

  Future<StoreResult> removeEvent(int id) => run(() async {
    await repo.deleteEvent(id);
    return 'تم حذف الإشعار.';
  });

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
      'format': cacheFormat,
      'owner': _owner,
      'version': _version,
      'selected_id': _selectedId,
      'pinned': _pinned,
      'synced_at': _syncedAt?.toIso8601String(),
      'persons': [for (final p in _persons.values) p.toApiLite()],
      'marriages': [for (final m in _marriages.values) m.toApi()],
    });
  }

  void _restore(Map<String, dynamic> j) {
    final persons = [
      for (final e in (j['persons'] as List? ?? const []))
        Person.fromApi((e as Map).cast<String, dynamic>()),
    ];
    _persons = {for (final p in persons) p.id: p};
    _marriages = {
      for (final e in (j['marriages'] as List? ?? const []))
        (e as Map)['id'] as int: Marriage.fromApi(e.cast<String, dynamic>()),
    };
    _version = j['version'] as int?;
    _selectedId = j['selected_id'] as int?;
    _pinned = j['pinned'] == true;
    _syncedAt = j['synced_at'] == null ? null : DateTime.tryParse(j['synced_at'] as String);
    _genealogy = null;
  }
}
