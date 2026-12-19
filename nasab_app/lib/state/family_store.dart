import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../data/repositories/snapshot_cache.dart';
import '../domain/genealogy.dart';
import '../domain/permissions.dart';
import '../models/app_role.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/me.dart';
import '../models/person.dart';
import '../models/stage.dart';
import 'outbox.dart';

enum LoadState { loading, ready, error }

/// Shown after a save made without a connection.
const kSavedOnDevice = 'حُفظ على الجهاز، وسيُرسل تلقائيًا عند عودة الاتصال.';
const kProposalSavedOnDevice = 'حُفظ على الجهاز، وسيُرسل للمراجعة المركزية عند عودة الاتصال.';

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
///
/// Without a connection, adding and editing persons and wives still works: the
/// write is kept in the [Outbox] on this device, shown in the tree at once, and
/// sent by the next [refresh] that reaches the server.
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

  /// The rows as the server last sent them: what the cache file holds.
  Map<int, Person> _basePersons = {};
  Map<int, Marriage> _baseMarriages = {};

  /// Writes of this account that the server has not accepted yet, in a file of
  /// their own: signing out (a 401 does it too) must never lose them.
  final Outbox _outbox = Outbox();
  late SnapshotCache _outboxFile = cache.named('outbox_0');

  /// Local id → the id the server gave, for screens opened before the sending.
  final Map<int, int> _aliases = {};

  /// Raised by [clear]: whatever was in flight then belongs to a past session.
  int _epoch = 0;
  Future<void>? _running;
  Future<void>? _queuedRun;

  /// What the app shows: the server's rows under the waiting writes.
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
      _genealogy ??= Genealogy(_persons.values.toList(), _marriages.values.toList(), aliases: _aliases);

  /// Writes kept on this device, oldest first.
  List<PendingOp> get unsent => _outbox.ops;

  /// How many are on their way, and how many the server refused (those wait
  /// for the user to settle them).
  int get unsentCount => _outbox.waiting;
  int get refusedCount => _outbox.refused;

  /// Whether a connection alone would send one. Those that hang on a refused
  /// write wait for the user, so asking the server again is no use.
  bool get canSendUnsent => _outbox.next != null;

  /// Whether person [id] shows something the server does not have yet.
  bool isUnsent(int id) => _outbox.touchesPerson(id);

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
    final epoch = _epoch;
    _owner = owner;
    // By account alone: a new role must not hide what was saved under the old.
    _outboxFile = cache.named('outbox_${owner?.split(':').first ?? '0'}');
    final unsent = await _outboxFile.read();
    var cached = await cache.read();
    if (epoch != _epoch) return;
    if (cached != null && cached['owner'] != owner) {
      await cache.clear();
      cached = null;
    }
    _outbox.restore(unsent);
    if (cached != null) {
      _restore(cached);
      _needsFullReload = cached['format'] != cacheFormat;
      _state = LoadState.ready;
      notifyListeners();
    }
    _selectedId ??= preferredSelectedId;
    await refresh();
  }

  /// Sends what was saved offline and brings the tree up to date. One runs at
  /// a time; a call made meanwhile gets a run of its own after it, so it sees
  /// the write it follows. [quiet] (the retry while offline) redraws nothing
  /// unless something changed.
  Future<void> refresh({bool quiet = false}) {
    final running = _running;
    if (running != null) {
      final epoch = _epoch;
      return _queuedRun ??= running.catchError((_) {}).then((_) {
        if (epoch != _epoch) return null;
        _queuedRun = null;
        return refresh(quiet: quiet);
      });
    }
    late final Future<void> run;
    run = _refresh(quiet).whenComplete(() {
      if (identical(_running, run)) _running = null;
    });
    return _running = run;
  }

  /// Delta sync (full snapshot when there is no base or the server says 410),
  /// plus events, places, pending count and the privacy setting.
  Future<void> _refresh(bool quiet) async {
    final epoch = _epoch;
    final before = (_state, _offline, _error);
    _syncing = true;
    if (!quiet) notifyListeners();
    try {
      // First the ones that may be in the tree already: reading it before they
      // are settled would show a person added once, twice.
      await _flush(epoch, onlyAttempted: true);
      await _syncTree(epoch);
      if (epoch == _epoch && _outbox.next != null) {
        await _flush(epoch);
        await _syncTree(epoch);
      }
      if (epoch != _epoch) return;
      final results = await Future.wait([
        repo.events(),
        repo.locations(),
        repo.pendingCount(),
        repo.hideSensitiveForMembers(),
      ]);
      if (epoch != _epoch) return;
      quiet = false;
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
      if (epoch != _epoch) return;
      if (_version != null && e.isNetwork) {
        _offline = true;
      } else if (_version == null) {
        _state = LoadState.error;
        _error = e.message;
      } else {
        _error = e.message;
      }
    } finally {
      if (epoch == _epoch) {
        _syncing = false;
        if (!quiet || before != (_state, _offline, _error)) notifyListeners();
      }
    }
  }

  /// A request outside the sync found no connection: say so now, and let the
  /// retry find out when it is back.
  void noteOffline() {
    if (_offline) return;
    _offline = true;
    notifyListeners();
  }

  Future<void> _syncTree(int epoch) async {
    if (epoch != _epoch) return;
    if (_version != null && !_needsFullReload) {
      try {
        final delta = await repo.changes(_version!);
        if (epoch == _epoch) _applyDelta(delta);
        return;
      } on ApiException catch (e) {
        if (!e.isGone) rethrow;
      }
    }
    final snap = await repo.snapshot();
    if (epoch != _epoch) return;
    _basePersons = {for (final p in snap.persons) p.id: p};
    _baseMarriages = {for (final m in snap.marriages) m.id: m};
    _version = snap.version;
    _needsFullReload = false;
    _rebuild();
  }

  void _applyDelta(TreeDelta d) {
    for (final p in d.persons) {
      _basePersons[p.id] = p;
    }
    for (final m in d.marriages) {
      _baseMarriages[m.id] = m;
    }
    for (final id in d.deletedPersons) {
      _basePersons.remove(id);
    }
    for (final id in d.deletedMarriages) {
      _baseMarriages.remove(id);
    }
    _version = d.version;
    _rebuild();
  }

  /// Lays the waiting writes over the server's rows. A selected person who is
  /// no longer there falls back to the parent he had on the screen.
  void _rebuild() {
    final current = _selectedId == null ? null : _persons[_selectedId];
    final (persons, marriages) = _outbox.overlay(_basePersons, _baseMarriages);
    _persons = persons;
    _marriages = marriages;
    _genealogy = null;
    _fixSelection(current?.fatherId ?? current?.motherId);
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
    id = _aliases[id] ?? id;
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

  /// Logout: never leave another account's tree on the device. The writes not
  /// sent yet stay in their own file, for when the same account signs in again.
  Future<void> clear() async {
    _epoch++;
    _running = null;
    _queuedRun = null;
    _syncing = false;
    _error = null;
    _outbox.restore(null);
    _aliases.clear();
    _basePersons = {};
    _baseMarriages = {};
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

  // ---- Writes: server first, then sync the tree; without a connection they
  // are kept on the device and sent by the next refresh that gets through. ----

  Future<WriteResult> _createPerson(Map<String, dynamic> fields) async =>
      (await _submit(OpKind.createPerson, fields: fields)).person!;

  /// [original] is the record the user was looking at.
  Future<WriteResult> _updatePerson(Person original, Map<String, dynamic> changes) async {
    final seen = original.toApiFields();
    final answer = await _submit(
      OpKind.updatePerson,
      id: original.id,
      fields: changes,
      before: {for (final k in changes.keys) k: seen[k]},
      version: original.version,
    );
    return answer.person!;
  }

  Future<_Answer> _updateMarriage(Marriage m, Map<String, dynamic> changes) {
    final seen = m.toApi();
    return _submit(
      OpKind.updateMarriage,
      id: m.id,
      fields: changes,
      before: {for (final k in changes.keys) k: seen[k]},
      version: m.version,
    );
  }

  /// Sends a write now, or keeps it on the device when there is no connection.
  /// While others wait it joins them, so they arrive in the order they were made.
  Future<_Answer> _submit(
    OpKind kind, {
    int? id,
    required Map<String, dynamic> fields,
    Map<String, dynamic> before = const {},
    int version = 1,
  }) async {
    // A form opened before its record was sent still holds the local ids.
    final real = _aliases[id];
    if (real != null) version = (kind.isPerson ? _persons[real]?.version : _marriages[real]?.version) ?? version;
    Map<String, dynamic> resolved(Map<String, dynamic> m) => {
      for (final e in m.entries) e.key: _aliases[e.value] ?? e.value,
    };
    var op = PendingOp(
      key: PendingOp.newKey(),
      kind: kind,
      id: real ?? id ?? _outbox.allocateId(),
      fields: resolved(fields),
      before: resolved(before),
      version: version,
      createdAt: DateTime.now(),
    );
    final epoch = _epoch;
    if (!_offline && _outbox.next == null && op.needs.isEmpty) {
      try {
        final answer = await _send(op);
        if (epoch == _epoch) _absorb(answer);
        return answer;
      } on ApiException catch (e) {
        if (!e.isNetwork || epoch != _epoch) rethrow;
        // It may have arrived with only the answer lost: the key settles that.
        op = op.copyWith(attempted: true);
        _offline = true;
      }
    }
    op = op.copyWith(review: _needsReview(op));
    _outbox.add(op);
    _rebuild();
    // Read before any wait: a sync under way may send it and renumber it.
    final kept = _Answer(
      person: !kind.isPerson
          ? null
          : op.review
          ? const Queued(0, kProposalSavedOnDevice, local: true)
          : Applied(_persons[op.id]!, kSavedOnDevice, local: true),
      marriage: kind.isPerson ? null : _marriages[op.id],
      local: true,
    );
    try {
      await _saveOutbox();
    } catch (_) {
      _outbox.discard(op.key);
      _rebuild();
      throw const ApiException(507, 'تعذر الحفظ على الجهاز.');
    }
    notifyListeners();
    unawaited(refresh(quiet: true));
    return kept;
  }

  /// Whether [op] goes for review, by the rules the server will apply. Throws
  /// when the account may not make it at all, so that nobody works offline on
  /// something that will be refused.
  bool _needsReview(PendingOp op) {
    const gone = ApiException(404, 'هذا السجل لم يعد موجوداً (ربما تم دمجه).');
    final g = genealogy;
    final EditDecision decision;
    switch (op.kind) {
      case OpKind.createPerson:
        final parent = g.byId(op.fields['father_id'] as int? ?? op.fields['mother_id'] as int?);
        if (parent == null) {
          if (role == AppRole.superAdmin) return false;
          throw const ApiException(422, 'يرجى اختيار الأب في السلسلة.');
        }
        decision = canAddChild(role, parent, g, branchRootId: branchRootId);
      case OpKind.updatePerson:
        final p = g.byId(op.id);
        if (p == null) throw gone;
        int? pick(String field, int? now) => op.fields.containsKey(field) ? op.fields[field] as int? : now;
        final parentId = pick('father_id', p.fatherId) ?? pick('mother_id', p.motherId);
        if (parentId != null && g.isUnder(parentId, p.id)) {
          throw const ApiException(422, 'لا يمكن جعل أحد الذرية أباً لجده.');
        }
        decision = canReparent(role, p, parentId, g, branchRootId: branchRootId);
      case OpKind.addMarriage || OpKind.updateMarriage:
        final husband = g.byId(op.fields['husband_id'] as int? ?? g.marriageById(op.id)?.husbandId);
        if (husband == null) throw gone;
        decision = canAddChild(role, husband, g, branchRootId: branchRootId);
        if (decision.ok && !decision.direct) {
          throw const ApiException(403, 'إضافة البطون متاحة للمشرفين والإدارة.');
        }
    }
    if (!decision.ok) throw ApiException(403, decision.reason!);
    return !decision.direct;
  }

  Future<_Answer> _send(PendingOp op) async {
    final f = op.fields;
    return switch (op.kind) {
      OpKind.createPerson => _Answer(person: await repo.createPerson(f, key: op.key)),
      OpKind.updatePerson => _Answer(person: await repo.updatePerson(op.id, f, op.version, key: op.key)),
      OpKind.addMarriage => _Answer(
        marriage: await repo.addMarriage(
          f['husband_id'] as int,
          f['wife_name'] as String,
          inside: f['origin_type'] != 'outside',
          wifeId: f['wife_id'] as int?,
          key: op.key,
        ),
      ),
      OpKind.updateMarriage => _Answer(marriage: await repo.updateMarriage(op.id, f, op.version, key: op.key)),
    };
  }

  /// Puts the server's answer among its rows at once: a sync that fails right
  /// after a write must not hide it. Never over a newer row (a repeated answer
  /// is as old as the first one).
  void _absorb(_Answer answer) {
    final marriage = answer.marriage;
    if (answer.person case Applied(:final person)) {
      if ((_basePersons[person.id]?.version ?? 0) <= person.version) {
        _basePersons[person.id] = Person.fromApi(person.toApiLite());
      }
    } else if (marriage != null && (_baseMarriages[marriage.id]?.version ?? 0) <= marriage.version) {
      _baseMarriages[marriage.id] = marriage;
    }
    _rebuild();
  }

  /// Sends the waiting writes in order. Stops at the first sign of no
  /// connection; a refused one is set aside for the user and the rest go on.
  /// [onlyAttempted] stops at the first that was never sent.
  Future<void> _flush(int epoch, {bool onlyAttempted = false}) async {
    final conflicts = <String, int>{};
    for (var op = _outbox.next; op != null; op = _outbox.next) {
      if (onlyAttempted && !op.attempted) return;
      if (!op.attempted) {
        // On disk before it leaves: the app may be closed before the answer.
        _outbox.replace(op.copyWith(attempted: true));
        await _saveOutbox();
        if (epoch != _epoch) return;
        if (_outbox.byKey(op.key) == null) continue;
      }
      try {
        final answer = await _send(op);
        if (epoch != _epoch) return;
        _settle(op, answer);
      } on ApiException catch (e) {
        if (epoch != _epoch) return;
        if (_comeBackLater(e)) rethrow;
        // Any other answer means it was never applied.
        op = op.copyWith(attempted: false);
        final tries = conflicts.update(op.key, (n) => n + 1, ifAbsent: () => 1);
        if (e.isConflict && onlyAttempted) {
          // Settled after the sync, against what is there now.
          _outbox.replace(op);
          await _saveOutbox();
          return;
        }
        if (e.isConflict && !op.kind.isCreate && tries <= 3) {
          await _reconcile(op);
          if (epoch != _epoch) return;
        } else {
          _outbox.replace(op.copyWith(error: () => _firstError(e)));
        }
        _rebuild();
      }
      await _saveOutbox();
      if (epoch != _epoch) return;
      notifyListeners();
    }
  }

  /// Nothing is wrong with the write itself: no connection, a session to
  /// renew, or too many requests at once.
  static bool _comeBackLater(ApiException e) => e.isNetwork || e.status == 401 || e.status == 429;

  void _settle(PendingOp op, _Answer answer) {
    final (id, version) = switch (answer) {
      _Answer(person: Applied(:final person)) => (person.id, person.version),
      _Answer(marriage: final Marriage m) => (m.id, m.version),
      _ => (null, 0),
    };
    if (id == null) {
      _outbox.sentForReview(op);
      _rebuild();
      return;
    }
    // An answer lost earlier may describe a record changed or deleted since,
    // which a delta no longer mentions: read the whole tree after this one.
    if (op.attempted) _needsFullReload = true;
    if (op.id != id) {
      _aliases[op.id] = id;
      if (_selectedId == op.id) _selectedId = id;
    }
    _outbox.sent(op, id: id, version: version);
    _absorb(answer);
  }

  /// The record changed on the server since [op] was made. When the fields it
  /// sets still hold what the user saw, only the version is brought up to date;
  /// when someone changed the same field, the user decides.
  Future<void> _reconcile(PendingOp op) async {
    final Map<String, dynamic> now;
    final int version;
    if (op.kind.isPerson) {
      final Person card;
      try {
        card = await repo.person(op.id);
      } on ApiException catch (e) {
        if (_comeBackLater(e)) rethrow;
        _outbox.replace(op.copyWith(error: () => _firstError(e)));
        return;
      }
      now = card.toApiFields();
      version = card.version;
    } else {
      final m = _baseMarriages[op.id];
      now = m?.toApi() ?? const {};
      version = m?.version ?? op.version;
    }
    final clash = op.fields.keys.any((k) => now[k] != op.before[k] && now[k] != op.fields[k]);
    _outbox.replace(
      clash
          ? op.copyWith(
              version: version,
              error: () => 'تم تعديل هذا السجل من مستخدم آخر.',
              current: () => {for (final k in op.fields.keys) k: now[k]},
            )
          : op.copyWith(version: version),
    );
  }

  static String _firstError(ApiException e) => e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message;

  Future<void> _saveOutbox() => _outbox.isEmpty ? _outboxFile.clear() : _outboxFile.write(_outbox.toJson());

  /// Sends a refused write again. After a conflict this keeps the user's value
  /// over the one shown as the current one.
  Future<void> retryUnsent(String key) async {
    final op = _outbox.byKey(key);
    if (op == null) return;
    _outbox.replace(op.copyWith(error: () => null, current: () => null, before: op.current));
    await _outboxChanged();
    await refresh();
  }

  /// Drops a write that was never accepted, with everything that hangs on it.
  Future<void> discardUnsent(String key) async {
    _outbox.discard(key);
    await _outboxChanged();
  }

  /// How many writes [discardUnsent] would drop with [key] (itself included).
  int unsentWith(String key) => _outbox.withDependents(key).length;

  Future<void> _outboxChanged() async {
    _rebuild();
    notifyListeners();
    await _saveOutbox();
  }

  /// The person card from what is on the device, for when the server cannot be
  /// asked: the tree row, what was typed here, and the permissions by the
  /// server's own rules. The phone and the national id are never cached, so
  /// they count as masked and an edit cannot erase them.
  Person? deviceCard(int id) {
    final g = genealogy;
    final p = g.byId(id);
    if (p == null) return null;
    final typed = _outbox.typedFor(p.id);
    final complete = _outbox.creationOf(p.id) != null;
    final update = canModify(role, p, g, branchRootId: branchRootId);
    final child = canAddChild(role, p, g, branchRootId: branchRootId);
    return p.copyWith(
      phone: typed['phone'],
      nationalId: typed['national_id'],
      masked: {
        ...p.masked,
        for (final f in const ['phone', 'national_id'])
          if (!complete && !typed.containsKey(f)) f,
      }.toList(),
      can: PersonCan(update: update.ok, direct: update.direct, addChild: child.ok, reason: update.reason),
    );
  }

  /// After a write: the server has it, so sync; one kept on the device is
  /// already on the screen and is sent by itself.
  Future<void> _afterWrite(WriteResult r) async {
    if (r.local) return;
    if (r is Queued) _pendingCount++;
    await refresh();
  }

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
      await _afterWrite(r);
      if (selectNew && r is Applied) select(r.person.id);
      return StoreResult(true, r.message, queued: r is Queued);
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
  }

  /// One write per entry of [edits], then one sync. [done] words the success
  /// for that many.
  Future<StoreResult> _updateEach(
    List<(Person, Map<String, dynamic>)> edits,
    String Function(int applied) done,
  ) async {
    var applied = 0, queued = 0;
    WriteResult? kept;
    String? error;
    for (final (p, changes) in edits) {
      try {
        final r = await _updatePerson(p, changes);
        if (r.local) {
          kept = r;
        } else if (r is Queued) {
          queued++;
          _pendingCount++;
        } else {
          applied++;
        }
      } on ApiException catch (x) {
        error ??= '${p.firstName}: ${_firstError(x)}';
      }
    }
    if (applied + queued > 0) await refresh();
    if (error != null) return StoreResult(false, error);
    if (kept != null) return StoreResult(true, kept.message, queued: kept is Queued);
    if (queued > 0) return StoreResult(true, 'أُرسلت التعديلات للمراجعة ($queued).', queued: true);
    return StoreResult(true, applied == 0 ? 'لا توجد تغييرات للحفظ.' : done(applied));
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
    return _write(() => _createPerson(fields), selectNew: selectNew);
  }

  /// Saves the fields of [edited] that differ from [original] (a record
  /// from the server, carrying its version and masked fields).
  Future<StoreResult> updatePerson(Person original, Person edited) {
    final changes = original.changedFields(_parentFix(edited));
    if (changes.isEmpty) {
      return Future.value(const StoreResult(true, 'لا توجد تغييرات للحفظ.'));
    }
    return _write(() => _updatePerson(original, changes));
  }

  /// Sets who is alive and who is deceased (the family card's mourning ribbon
  /// follows it): one write per changed person, then one sync. Members' changes
  /// go for review like any other edit.
  Future<StoreResult> setAlive(Map<int, bool> alive) => _updateEach([
    for (final e in alive.entries)
      if (genealogy.byId(e.key) case final p? when p.isAlive != e.value) (p, {'is_alive': e.value}),
  ], (n) => 'تم حفظ الحالة ($n).');

  /// Like [updatePerson] but throws [ApiException] (field errors, 409) so a
  /// form can show them in place.
  Future<WriteResult> savePersonChanges(Person original, Map<String, dynamic> changes) async {
    final r = await _updatePerson(original, changes);
    await _afterWrite(r);
    return r;
  }

  /// Like [addPerson] but throws [ApiException] for in-form errors.
  Future<WriteResult> createPersonOrThrow(Person draft) async {
    draft = _parentFix(draft);
    final fields = {
      for (final e in draft.copyWith(firstName: draft.firstName.trim()).toApiFields().entries)
        if (e.value != null) e.key: e.value,
    };
    final r = await _createPerson(fields);
    await _afterWrite(r);
    if (r is Applied) select(r.person.id);
    return r;
  }

  /// Adds a new father above [childId] (who has none). Super admin only, and
  /// only with a connection.
  Future<StoreResult> addFatherOf(int childId, String name, {String? nickname}) {
    if (name.trim().isEmpty) {
      return Future.value(const StoreResult(false, 'يرجى إدخال الاسم.'));
    }
    childId = _aliases[childId] ?? childId;
    if (isLocalId(childId)) return Future.value(const StoreResult(false, ApiException.connection));
    return _write(
      () => repo.addFatherOf(childId, name.trim(), nickname: nickname),
      selectNew: true,
    );
  }

  /// Deletes [id] with its whole branch. Super admin only, and only with a
  /// connection: the branch may have grown since the last sync. Someone added
  /// here and not sent yet is simply dropped.
  Future<StoreResult> deletePerson(int id) async {
    id = _aliases[id] ?? id;
    final creation = _outbox.creationOf(id);
    if (creation != null) {
      final keys = _outbox.withDependents(creation.key);
      final n = _outbox.ops.where((o) => o.kind == OpKind.createPerson && keys.contains(o.key)).length;
      await discardUnsent(creation.key);
      return StoreResult(true, n == 1 ? 'تم حذف الاسم وكل بياناته.' : 'تم حذف الاسم وذريته ($n) وكل بياناتهم.');
    }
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
    final answer = await _submit(
      OpKind.addMarriage,
      fields: {
        'husband_id': husbandId,
        'wife_name': wifeName,
        'origin_type': originType == Marriage.insideLabel ? 'inside' : 'outside',
        'wife_id': ?wifeId,
      },
    );
    notifyListeners();
    return answer.marriage!;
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
    return _write(() => _updatePerson(p, {'bio': text.isEmpty ? null : text}));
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
      var local = (await _updateMarriage(m, {'wife_name': text})).local;
      if (w != null && w.fatherId == null && w.motherId == null && w.firstName == m.wifeName) {
        local = (await _updatePerson(w, {'first_name': text})).local || local;
      }
      if (local) return const StoreResult(true, kSavedOnDevice);
      await refresh();
      return StoreResult(true, 'تم تعديل اسم الزوجة إلى «$text».');
    } on ApiException catch (e) {
      await refresh();
      return StoreResult(false, _firstError(e));
    }
  }

  /// Links the wife of [m] (recorded by name only) to her own record [wifeId]
  /// in the tree, so she carries her own alive/deceased status.
  Future<StoreResult> linkWife(Marriage m, int wifeId) async {
    try {
      if ((await _updateMarriage(m, {'wife_id': wifeId})).local) return const StoreResult(true, kSavedOnDevice);
      await refresh();
      return const StoreResult(true, 'تم ربط الزوجة بسجلها.');
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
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
      final r = await _createPerson({
        for (final e in draft.toApiFields().entries)
          if (e.value != null) e.key: e.value,
      });
      if (r is! Applied) {
        await _afterWrite(r);
        return StoreResult(true, r.message, queued: r is Queued);
      }
      if ((await _updateMarriage(m, {'wife_id': r.person.id})).local) return const StoreResult(true, kSavedOnDevice);
      await refresh();
      return StoreResult(true, 'تم تسجيل «${m.wifeName}» ${alive ? 'على قيد الحياة' : 'متوفاة'}.');
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
  }

  /// Records [kids] (children of the husband of marriage [marriageId]) as born
  /// of that marriage: one write per child, then one sync.
  Future<StoreResult> assignToMarriage(Iterable<Person> kids, int marriageId) => _updateEach([
    for (final k in kids)
      if (genealogy.byId(k.id) case final p? when p.marriageId != marriageId) (p, {'marriage_id': marriageId}),
  ], (n) => 'تم ربط الأبناء بأمهم ($n).');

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
      'persons': [for (final p in _basePersons.values) p.toApiLite()],
      'marriages': [for (final m in _baseMarriages.values) m.toApi()],
      'events': [for (final e in _events) e.toApi()],
      'locations': _locations,
      'pending_count': _pendingCount,
      'hide_sensitive': _hideSensitiveForMembers,
    });
  }

  void _restore(Map<String, dynamic> j) {
    final persons = [
      for (final e in (j['persons'] as List? ?? const []))
        Person.fromApi((e as Map).cast<String, dynamic>()),
    ];
    _basePersons = {for (final p in persons) p.id: p};
    _baseMarriages = {
      for (final e in (j['marriages'] as List? ?? const []))
        (e as Map)['id'] as int: Marriage.fromApi(e.cast<String, dynamic>()),
    };
    _version = j['version'] as int?;
    _selectedId = j['selected_id'] as int?;
    _pinned = j['pinned'] == true;
    _syncedAt = j['synced_at'] == null ? null : DateTime.tryParse(j['synced_at'] as String);
    // The home page, absent from a cache written by an older version.
    _events = [
      for (final e in (j['events'] as List? ?? const [])) FamilyEvent.fromApi((e as Map).cast<String, dynamic>()),
    ];
    _locations = (j['locations'] as Map? ?? const {}).cast<String, int>();
    _pendingCount = j['pending_count'] as int? ?? 0;
    _hideSensitiveForMembers = j['hide_sensitive'] as bool? ?? true;
    _rebuild();
  }
}

/// What a write came back with: a person's result, or a marriage.
class _Answer {
  const _Answer({this.person, this.marriage, this.local = false});
  final WriteResult? person;
  final Marriage? marriage;

  /// Kept on the device instead of reaching the server.
  final bool local;
}
