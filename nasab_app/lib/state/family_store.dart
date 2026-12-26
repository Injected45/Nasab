import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../data/media_store.dart';
import '../data/offline_pack.dart';
import '../data/repositories/family_repository.dart';
import '../data/repositories/snapshot_cache.dart';
import '../data/shared_exports.dart';
import '../domain/accounts.dart';
import '../domain/arabic_normalizer.dart';
import '../domain/exporters.dart';
import '../domain/genealogy.dart';
import '../domain/permissions.dart';
import '../domain/phone.dart';
import '../models/app_role.dart';
import '../models/family_document.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/me.dart';
import '../models/person.dart';
import '../models/suggestion.dart';
import '../models/stage.dart';
import 'family_view.dart';
import 'outbox.dart';

enum LoadState { loading, ready, error }

/// Shown after a save made without a connection.
/// DocumentController::ADMIN_ONLY.
const kDocumentsAdminOnly = 'إضافة الوثائق وتعديلها للإدارة العليا فقط.';

const kSavedOnDevice = 'حُفظ على الجهاز، وسيُرسل تلقائيًا عند عودة الاتصال.';
const kProposalSavedOnDevice = 'حُفظ على الجهاز، وسيُرسل للمراجعة المركزية عند عودة الاتصال.';

/// What a member may not propose about a wife (the server's MarriageWriter::DIRECT_ONLY).
const kWifeDirectOnly = 'تعديل معلومات الزوجة وربطها بسجلها متاح للمشرفين والإدارة.';

/// MarriageWriter::DELETE_ADMIN_ONLY and HAS_CHILDREN (owner, 2026-12-26).
const kWifeDeleteAdminOnly = 'حذف الزوجة من صلاحية المشرف العام فقط.';
const kWifeHasChildren = 'لا يمكن حذف هذه الزوجة لأن لها أبناء مسجّلين.';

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
/// Without a connection everything still works: a write is kept in the [Outbox]
/// on this device, shown at once, and sent by the next [refresh] that reaches
/// the server. What the app shows beside the tree (private fields, pictures and
/// recordings, requests, accounts, history) is kept too, as an [OfflinePack].
class FamilyStore extends ChangeNotifier {
  /// [vault] keeps what must not lie on the device in the open: the phones, the
  /// accounts and the private values of unsent writes.
  FamilyStore({required this.repo, required this.cache, SnapshotCache? vault, this.media = const NoMediaStore()})
    : vault = vault ?? cache.named('vault');

  final FamilyRepository repo;
  final SnapshotCache cache;
  final SnapshotCache vault;

  /// The device's copies of the pictures and recordings.
  final MediaStore media;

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
  late SnapshotCache _secretsFile = vault.named('secrets_0');
  late MediaStore _unsentFiles = media.named('unsent_0');

  /// Accepted by the server, but not in what was read from it yet. [rows] is
  /// false once the tree has been read and only the lists beside it have not.
  List<({PendingOp op, bool rows})> _recent = [];

  /// Local id → the id the server gave, for screens opened before the sending.
  final Map<int, int> _aliases = {};

  /// Raised by [clear]: whatever was in flight then belongs to a past session.
  int _epoch = 0;
  Future<void>? _running;
  Future<void>? _queuedRun;

  /// What the app shows: the server's data under the waiting writes.
  FamilyView _view = FamilyView(persons: const {}, marriages: const {});
  Map<int, Person> get _persons => _view.persons;
  Map<int, Marriage> get _marriages => _view.marriages;

  /// The lists as the server last sent them.
  OfflinePack? _pack;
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
  /// without some fields (2 added the biography, the places and the source; 3
  /// what is written about a wife from outside),
  /// and a delta only re-sends rows that changed, so those rows would stay
  /// incomplete for good. Raise this whenever the fields of a snapshot row
  /// change: the next start shows the old rows at once, then reloads the
  /// whole tree.
  static const cacheFormat = 3;
  bool _needsFullReload = false;

  LoadState get state => _state;
  String? get error => _error;
  bool get offline => _offline;
  bool get syncing => _syncing;
  DateTime? get syncedAt => _syncedAt;
  List<Person> get persons => genealogy.persons;
  List<Marriage> get marriages => genealogy.marriages;
  List<FamilyEvent> get events => List.unmodifiable(_view.events);
  Map<String, int> get locations => _locations;

  /// Without the requests decided here since they were counted.
  int get pendingCount => _pendingCount - (_pack?.requests.length ?? 0) + _view.requests.length;

  /// Whether the lists beside the tree are on this device (they come with the
  /// first sync of an account).
  bool get hasLists => _pack != null;

  /// An approver: the requests waiting for a decision. Anyone else: his own.
  List<ChangeRequestItem> get requests => List.unmodifiable(_view.requests);

  /// A super admin: every suggestion. Anyone else: his own. Newest first.
  List<Suggestion> get suggestions => List.unmodifiable(_view.suggestions);

  Suggestion? suggestionById(int id) => _view.suggestions.where((s) => s.id == (_aliases[id] ?? id)).firstOrNull;

  /// «الوثائق والمصادر», newest first, with the device's copy of each picture
  /// and, once read online, a link for a device that keeps no files (the web).
  List<FamilyDocument> get documents => [for (final d in _view.documents) _withDocumentFile(d)];

  /// The documents that name person [id].
  List<FamilyDocument> documentsOf(int id) {
    final real = _aliases[id] ?? id;
    return [
      for (final d in _view.documents)
        if (d.personIds.any((p) => (_aliases[p] ?? p) == real)) _withDocumentFile(d),
    ];
  }

  FamilyDocument? documentById(int id) =>
      documents.where((d) => d.id == (_aliases[id] ?? id)).firstOrNull;

  /// Document id → its signed links (the picture, its thumbnail), from the
  /// last [loadDocumentLinks].
  Map<int, ({String url, String? thumb})> _documentLinks = const {};

  FamilyDocument _withDocumentFile(FamilyDocument d) => d.copyWith(
    path: () => d.file == null ? media.pathOf(d.fileName) : _unsentFiles.pathOf(d.file!),
    thumbPath: () => d.file == null ? media.pathOf(d.thumbName) : null,
    url: () => _documentLinks[d.id]?.url,
    thumbUrl: () => _documentLinks[d.id]?.thumb,
  );

  /// Fresh links to the pictures (they expire after 30 minutes), for what has
  /// no copy on this device. Quietly nothing without a connection.
  Future<void> loadDocumentLinks() async {
    final epoch = _epoch;
    if (_offline || !documents.any((d) => d.path == null && d.file == null)) return;
    try {
      final links = {
        for (final d in await repo.documents())
          if (d.url case final String url) d.id: (url: url, thumb: d.thumbUrl),
      };
      if (epoch != _epoch) return;
      // The server gives the same links for half an hour: nothing to draw again.
      if (mapEquals(links, _documentLinks)) return;
      _documentLinks = links;
      notifyListeners();
    } on ApiException catch (e) {
      if (e.isNetwork) noteOffline();
    }
  }

  /// The suggestions the administration has not opened yet.
  int get newSuggestions => _view.suggestions.where((s) => s.status == SuggestionStatus.fresh).length;

  /// The accounts (super admin).
  List<UserAccount> get users => List.unmodifiable(_view.users);

  /// What account [id] added and changed, as of the last sync.
  UserActivity activityOf(int id) => _pack?.activity[id] ?? const UserActivity();

  /// The newest changes of person [id] (super admin).
  List<AuditEntry> historyOf(int id) => _pack?.history[_aliases[id] ?? id] ?? const [];
  bool get isEmpty => _persons.isEmpty;

  /// The same object until a person or a marriage changes, so a screen that
  /// selects it alone is not drawn again by a sync that brought nothing.
  Genealogy get genealogy =>
      _genealogy ??= Genealogy(_persons.values.toList(), _marriages.values.toList(), aliases: _aliases, scope: _scope);

  /// The part of the tree this account sees; null: the whole tree.
  TreeScopeInfo? get scope => _scope;
  TreeScopeInfo? _scope;

  /// Takes the part the server says this device holds; the tree is read anew
  /// when the names above the ceiling (their count) changed.
  void _takeScope(TreeScopeInfo? scope) {
    String? key(TreeScopeInfo? s) => s == null ? null : jsonEncode(s.toApi());
    if (key(scope) != key(_scope)) _genealogy = null;
    _scope = scope;
  }

  /// Writes kept on this device, oldest first.
  List<PendingOp> get unsent => _outbox.ops;

  /// How many are on their way, and how many the server refused (those wait
  /// for the user to settle them).
  int get unsentCount => _outbox.waiting;
  int get refusedCount => _outbox.refused;

  /// Whether a connection alone would send one. Those that hang on a refused
  /// write wait for the user, so asking the server again is no use.
  bool get canSendUnsent => _outbox.next != null || _outbox.nextMedia != null;

  /// Whether person [id] shows something the server does not have yet.
  bool isUnsent(int id) => _outbox.touchesPerson(id);
  bool isUnsentAccount(int id) =>
      _outbox.ops.any((o) => o.kind.record == OpRecord.user && o.id == id && !o.refused);

  /// What an unsent write is about, even when the write itself hides it: the
  /// record as the server has it, or the name it was given here.
  String? nameOf(int id) =>
      (_persons[id] ?? _basePersons[id])?.firstName ?? _outbox.creationOf(id)?.fields['first_name'] as String?;
  ChangeRequestItem? requestById(int id) => _pack?.requests.where((r) => r.id == id).firstOrNull;
  FamilyEvent? eventById(int id) => [..._events, ..._view.events].where((e) => e.id == id).firstOrNull;
  UserAccount? userById(int id) => [..._view.users, ...?_pack?.users].where((u) => u.id == id).firstOrNull;

  /// Places actually recorded («غير محدد» is the server's bucket for none).
  int get knownPlaceCount => _locations.keys.where((k) => k != unknownPlace).length;
  static const unknownPlace = 'غير محدد';

  /// The signed-in account (set by the session); drives UI hints only.
  Me? get me => _me;
  AppRole get role => _me?.role ?? AppRole.member;
  int? get branchRootId => _me?.branchRootPersonId;
  bool get hideSensitiveForMembers => _view.hideSensitive;

  /// Whether private fields are visible to this viewer. The server already
  /// strips what may not be seen; this only picks the right placeholder.
  bool get showSensitive =>
      (_me?.capabilities.viewSensitive ?? false) || !hideSensitiveForMembers;

  int get selectedId => _selectedId ?? (_persons.isEmpty ? 0 : _persons.keys.first);
  Person? get selected =>
      genealogy.byId(_selectedId) ?? (_persons.isEmpty ? null : _persons.values.first);

  /// Whether [id] is the person the user explicitly pinned.
  bool isPinned(int id) => _pinned && _selectedId == id;

  void attachMe(Me? me) {
    _me = me;
    notifyListeners();
  }

  /// Reads the account again ([AuthStore.recheck], set by the session). The
  /// server answers a delta with 410 when the administration changed what the
  /// account is, so this runs then, before the tree is read again, and the
  /// session hands a changed account to [adopt].
  Future<void> Function()? checkAccount;

  /// The administration gave this account another role or another part of
  /// the tree while it is in use ([Me.cacheOwner] differs; owner, 2026-12-22:
  /// no new sign-in for that). The whole tree and the lists beside it are read
  /// again under it, in place: the rows the server sends replace all the old
  /// ones, and no screen is closed under a write that is still on its way.
  /// What was not sent yet stays (its file is the account's, not the role's).
  Future<void> adopt(Me me) async {
    _me = me;
    _owner = me.cacheOwner;
    _needsFullReload = true;
    _pack = null;
    _packDue = true;
    notifyListeners();
    await _clearPack();
    await refresh();
  }

  /// Cache first (instant, offline-capable), then sync with the server.
  Future<void> start({int? preferredSelectedId, String? owner}) async {
    final epoch = _epoch;
    _owner = owner;
    // By account alone: a new role must not hide what was saved under the old.
    final account = owner?.split(':').first ?? '0';
    _outboxFile = cache.named('outbox_$account');
    _secretsFile = vault.named('secrets_$account');
    _unsentFiles = media.named('unsent_$account');
    final unsent = await _outboxFile.read();
    final secrets = unsent == null ? null : await _quietly(_secretsFile.read);
    final pack = await _readPack(owner);
    await _quietly(media.open);
    await _quietly(_unsentFiles.open);
    final chosen = await _quietly(_selectionFile.read);
    var cached = await cache.read();
    if (epoch != _epoch) return;
    if (cached != null && cached['owner'] != owner) {
      await _wipe();
      if (epoch != _epoch) return;
      cached = null;
    }
    _outbox.restore(unsent, secrets);
    _savedSecrets = secrets ?? const {};
    if (cached != null) {
      _pack = pack;
      _restore({
        ...cached,
        if (chosen != null && chosen['owner'] == owner)
          for (final k in const ['selected_id', 'pinned']) k: chosen[k],
      });
      _needsFullReload = cached['format'] != cacheFormat;
      _state = LoadState.ready;
      notifyListeners();
    }
    _selectedId ??= preferredSelectedId;
    if (Outbox.holdsPrivate(unsent)) {
      await _quietly(_saveOutbox);
      if (epoch != _epoch) return;
    }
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
      final accepted = [for (final r in _recent) r.op.key];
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
      _rebuild();
      await _persist();
      await _syncPack(epoch, accepted);
      unawaited(_syncMedia());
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
    final accepted = {for (final r in _recent) r.op.key};
    if (_version != null && !_needsFullReload) {
      try {
        final delta = await repo.changes(_version!, scope: _scope?.hash);
        if (epoch != _epoch) return;
        _treeHas(accepted);
        _takeScope(delta.scope);
        _applyDelta(delta);
        return;
      } on ApiException catch (e) {
        if (!e.isGone) rethrow;
        if (epoch != _epoch) return;
        // Perhaps the account itself changed (another role, another part):
        // that comes first, or the tree would be read twice.
        await _quietly(() async {
          await checkAccount?.call();
        });
        if (epoch != _epoch) return;
        // What this account may see changed: nothing read before it may stay.
        _pack = null;
        await _clearPack();
        if (epoch != _epoch) return;
      }
    }
    final snap = await repo.snapshot();
    if (epoch != _epoch) return;
    _treeHas(accepted);
    _basePersons = {for (final p in snap.persons) p.id: p};
    _baseMarriages = {for (final m in snap.marriages) m.id: m};
    _takeScope(snap.scope);
    _version = snap.version;
    _needsFullReload = false;
    _rebuild();
  }

  /// The tree was read after the writes with these [keys] were accepted.
  void _treeHas(Set<String> keys) =>
      _recent = [for (final r in _recent) (op: r.op, rows: r.rows && !keys.contains(r.op.key))];

  // ---- The lists beside the tree ----

  bool _packDue = true;
  int? _packVersion;
  int? _packPending;
  DateTime? _packAt;

  /// Reads the lists again when something may have changed them. Their failure
  /// is not the tree's: what the device has stays, and the next sync tries.
  /// [accepted]: the writes the server had taken before this sync read it.
  Future<void> _syncPack(int epoch, List<String> accepted) async {
    final old = _packAt == null || DateTime.now().difference(_packAt!) > const Duration(minutes: 10);
    if (!_packDue && _pack != null && !old && _packVersion == _version && _packPending == _pendingCount) return;
    final version = _version, pending = _pendingCount;
    _packDue = false;
    final OfflinePack pack;
    try {
      pack = await repo.offlinePack(_pack);
    } on ApiException {
      _packDue = true;
      return;
    }
    if (epoch != _epoch) return;
    final changed = !mapEquals(pack.hashes, _pack?.hashes);
    _pack = pack;
    _packVersion = version;
    _packPending = pending;
    _packAt = DateTime.now();
    _recent.removeWhere((r) => accepted.contains(r.op.key));
    _rebuild();
    if (changed) await _savePack();
  }

  /// Brings the lists up to date, for a screen that has just been opened.
  Future<void> refreshLists() {
    _packDue = true;
    return refresh();
  }

  Future<OfflinePack?> _readPack(String? owner) async {
    Map<String, dynamic> part(Map<String, dynamic>? j) =>
        j == null || j['owner'] != owner ? const {} : (j['sections'] as Map).cast<String, dynamic>();
    try {
      final sections = {
        ...part(await cache.named('pack').read()),
        ...part(await _quietly(() => vault.named('pack').read())),
      };
      return sections.isEmpty ? null : OfflinePack(sections);
    } catch (_) {
      return null; // Read again from the server.
    }
  }

  Future<void> _savePack() async {
    final pack = _pack;
    if (pack == null) return;
    Map<String, dynamic> part({required bool secret}) => {'owner': _owner, 'sections': pack.toJson(secret: secret)};
    final plain = part(secret: false), secret = part(secret: true);
    await _quietly(() => cache.named('pack').write(plain));
    await _quietly(() => vault.named('pack').write(secret));
  }

  Future<void> _clearPack() async {
    _packDue = true;
    await _quietly(cache.named('pack').clear);
    await _quietly(vault.named('pack').clear);
  }

  /// Everything read from the server goes; the unsent writes stay.
  Future<void> _wipe() async {
    await cache.clear();
    await _quietly(_selectionFile.clear);
    await _clearPack();
    await _quietly(() async {
      await media.open();
      await media.keepOnly(const {});
    });
  }

  /// The device's secure storage and disk may fail: the app then works with
  /// what it has in memory.
  static Future<T?> _quietly<T>(Future<T?> Function() action) async {
    try {
      return await action();
    } catch (_) {
      return null;
    }
  }

  // ---- Pictures and recordings: apart from the rest, one at a time ----

  Future<void>? _mediaRun;

  /// Sends the files that wait here, then fetches the ones the device lacks.
  Future<void> _syncMedia() {
    final running = _mediaRun;
    if (running != null) return running;
    late final Future<void> run;
    run = _runMedia(_epoch).whenComplete(() {
      if (identical(_mediaRun, run)) _mediaRun = null;
    });
    return _mediaRun = run;
  }

  /// Completes when the files have been sent and fetched.
  @visibleForTesting
  Future<void> mediaSettled() async {
    while (_mediaRun != null) {
      await _mediaRun;
    }
  }

  Future<void> _runMedia(int epoch) async {
    var sent = false;
    for (var op = _outbox.nextMedia; op != null; op = _outbox.nextMedia) {
      if (!op.attempted) {
        _outbox.replace(op.copyWith(attempted: true));
        await _saveOutbox();
        if (epoch != _epoch) return;
        if (_outbox.byKey(op.key) == null) continue;
      }
      final file = op.fields['file'] as String?;
      try {
        final bytes = file == null ? null : await _quietly(() => _unsentFiles.read(file));
        if (epoch != _epoch) return;
        if (op.kind.uploads && bytes == null) throw const ApiException(422, 'الملف لم يعد على هذا الجهاز.');
        final answer = await _send(op, bytes: bytes);
        if (epoch != _epoch) return;
        _settle(op, answer);
        sent = true;
        if (op.kind == OpKind.uploadImage) {
          final name = SourceImage(id: answer.id!, title: '').fileName;
          await _quietly(() => media.save(name, bytes!));
        }
        await _removeFiles([op]);
      } on ApiException catch (e) {
        if (epoch != _epoch) return;
        if (_comeBackLater(e)) {
          if (e.isNetwork) noteOffline();
          return;
        }
        if (_alreadyDone(op, e)) {
          _settle(op, const _Answer());
        } else {
          _outbox.replace(op.copyWith(attempted: false, error: () => _firstError(e)));
          _rebuild();
        }
      }
      await _saveOutbox();
      if (epoch != _epoch) return;
      notifyListeners();
    }
    if (sent) await refresh();
    if (epoch == _epoch) await _fetchFiles(epoch);
  }

  Future<void> _fetchFiles(int epoch) async {
    final pack = _pack;
    if (!media.available || pack == null) return;
    final files = pack.files;
    await _quietly(() => media.keepOnly(files.keys.toSet()));
    for (final MapEntry(key: name, value: file) in files.entries) {
      if (media.pathOf(name) != null) continue;
      try {
        final bytes = await repo.file(file);
        if (epoch != _epoch) return;
        await media.save(name, bytes);
        if (epoch != _epoch) {
          // Signed out while it was being written.
          await media.remove(name);
          return;
        }
        notifyListeners();
      } on ApiException catch (e) {
        if (_comeBackLater(e) || epoch != _epoch) return;
      } catch (_) {
        return; // A full disk: the picture is still read from the server.
      }
    }
  }

  Future<void> _removeFiles(Iterable<PendingOp> ops) async {
    final store = _unsentFiles;
    for (final op in ops) {
      final file = op.fields['file'] as String?;
      if (file != null) await _quietly(() => store.remove(file));
    }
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

  /// Lays the waiting writes over the server's data. Refused ones, proposals
  /// and whatever hangs on them are left out: the app shows what is accepted or
  /// still on its way there. A selected person who is no longer there falls
  /// back to the parent he had on the screen.
  void _rebuild() {
    final current = _selectedId == null ? null : _persons[_selectedId];
    final view = FamilyView(
      persons: _basePersons,
      marriages: _baseMarriages,
      events: _events,
      pack: _pack,
      hideSensitive: _hideSensitiveForMembers,
      author: _me?.name,
      authorId: _me?.id,
    );
    for (final r in _recent) {
      view.apply(r.op, rows: r.rows);
    }
    for (final op in _outbox.ops) {
      if (!op.refused && !op.review) view.apply(op);
    }
    if (!mapEquals(view.persons, _persons) || !mapEquals(view.marriages, _marriages)) _genealogy = null;
    _view = view;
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
    if (!_persons.containsKey(id) || (_selectedId == id && _pinned == pin)) return;
    _selectedId = id;
    _pinned = pin;
    notifyListeners();
    _saveSelection();
  }

  void unselect() {
    if (!_pinned) return;
    _pinned = false;
    notifyListeners();
    _saveSelection();
  }

  /// The selection has a small file of its own: every tap on a name changes it,
  /// and the whole tree need not be written again while his card is opening.
  late final SnapshotCache _selectionFile = cache.named('selection');

  Future<void> _saveSelection() async {
    if (_version == null) return;
    await _quietly(() => _selectionFile.write({'owner': _owner, 'selected_id': _selectedId, 'pinned': _pinned}));
  }

  /// Ids of [id] and every descendant beneath it (through fathers, and
  /// through mothers for children recorded under their mother alone).
  Set<int> branchIds(int id) => _view.branchIds(id);

  /// Logout: never leave another account's tree on the device. The writes not
  /// sent yet stay in their own file, for when the same account signs in again.
  Future<void> clear() async {
    _epoch++;
    _running = null;
    _queuedRun = null;
    _syncing = false;
    _error = null;
    _mediaRun = null;
    _outbox.restore(null);
    _savedSecrets = const {};
    _recent = [];
    _aliases.clear();
    _basePersons = {};
    _baseMarriages = {};
    _pack = null;
    _packDue = true;
    _documentLinks = const {};
    _hideSensitiveForMembers = true;
    _view = FamilyView(persons: const {}, marriages: const {});
    _events = const [];
    _locations = const {};
    _version = null;
    _scope = null;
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
    await _wipe();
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
  /// While others wait it joins them, so they arrive in the order they were
  /// made. [request]: the proposal an approval is about. [bytes]: the file of an
  /// upload, kept beside the write until both are sent.
  Future<_Answer> _submit(
    OpKind kind, {
    int? id,
    required Map<String, dynamic> fields,
    Map<String, dynamic> before = const {},
    int version = 1,
    int? request,
    List<int>? bytes,
    void Function(double progress)? onProgress,
  }) async {
    // A form opened before its record was sent still holds the local ids.
    final real = _aliases[id];
    if (real != null) {
      version = (kind.record == OpRecord.marriage ? _marriages[real]?.version : _persons[real]?.version) ?? version;
    }
    Map<String, dynamic> resolved(Map<String, dynamic> m) => {
      for (final e in m.entries)
        e.key: switch (e.value) {
          final List<dynamic> ids => [for (final v in ids) _aliases[v] ?? v],
          final v => _aliases[v] ?? v,
        },
    };
    final key = PendingOp.newKey();
    final ext = RegExp(r'\.[A-Za-z0-9]{1,5}$').stringMatch(fields['filename'] as String? ?? '') ?? '';
    var op = PendingOp(
      key: key,
      kind: kind,
      id: real ?? id ?? (kind.creates ? _outbox.allocateId() : 0),
      fields: {...resolved(fields), if (bytes != null) 'file': '$key${ext.toLowerCase()}'},
      before: resolved(before),
      version: version,
      request: request,
      createdAt: DateTime.now(),
    );
    final epoch = _epoch;
    final ahead = kind.media ? _outbox.nextMedia : _outbox.next;
    if (!_offline && ahead == null && op.needs.isEmpty) {
      try {
        final answer = await _send(op, bytes: bytes, onProgress: onProgress);
        if (epoch == _epoch) _settle(op, answer);
        return answer;
      } on ApiException catch (e) {
        if (!e.isNetwork || epoch != _epoch) rethrow;
        // It may have arrived with only the answer lost: the key settles that.
        op = op.copyWith(attempted: true);
        _offline = true;
      }
    }
    op = op.copyWith(review: _checkOffline(op));
    const failed = ApiException(507, 'تعذر الحفظ على الجهاز.');
    if (bytes != null) {
      if (!media.available) throw const ApiException(0, ApiException.connection);
      try {
        await _unsentFiles.save(op.fields['file'] as String, bytes);
      } catch (_) {
        throw failed;
      }
      if (epoch != _epoch) throw const ApiException(401, 'يرجى تسجيل الدخول.');
    }
    final replaced = _outbox.discardWhere((o) => _replaces(op, o));
    _outbox.add(op);
    _rebuild();
    // Read before any wait: a sync under way may send it and renumber it.
    final kept = _Answer(
      person: op.review
          ? const Queued(0, kProposalSavedOnDevice, local: true)
          : switch (kind) {
              OpKind.createPerson || OpKind.updatePerson || OpKind.addFather =>
                Applied(_persons[op.id]!, kSavedOnDevice, local: true),
              _ => null,
            },
      marriage: kind.record == OpRecord.marriage ? _marriages[op.id] : null,
      message: kSavedOnDevice,
      local: true,
    );
    try {
      await _saveOutbox();
    } catch (_) {
      await _removeFiles(_outbox.discard(op.key));
      _rebuild();
      throw failed;
    }
    await _removeFiles(replaced);
    notifyListeners();
    unawaited(refresh(quiet: true));
    return kept;
  }

  /// Whether [op] leaves nothing for the earlier [o] to do. One that may have
  /// reached the server already is never dropped.
  static bool _replaces(PendingOp op, PendingOp o) =>
      o.kind == op.kind &&
      !o.attempted &&
      switch (op.kind) {
        OpKind.setPrivacy || OpKind.changePassword => true,
        OpKind.uploadNarration => o.id == op.id,
        _ => false,
      };

  /// Whether [op] goes for review, by the rules the server will apply. Throws
  /// when the account may not make it at all, so that nobody works offline on
  /// something that will be refused.
  bool _checkOffline(PendingOp op) {
    const gone = ApiException(404, 'هذا السجل لم يعد موجوداً (ربما تم دمجه).');
    final g = genealogy;
    final EditDecision decision;
    void adminOnly(String why) {
      if (role != AppRole.superAdmin) throw ApiException(403, why);
    }

    switch (op.kind) {
      case OpKind.addFather:
        adminOnly('إضافة الأب الأعلى من صلاحية المشرف العام فقط.');
        final child = g.byId(op.fields['child_id'] as int?);
        if (child == null) throw gone;
        if (child.fatherId != null) throw const ApiException(422, 'لهذا الاسم أب مسجل بالفعل.');
        return false;
      case OpKind.deletePerson:
        adminOnly('حذف الأسماء من صلاحية المشرف العام فقط.');
        if (g.byId(op.id) == null) throw gone;
        return false;
      case OpKind.deleteMarriage:
        adminOnly(kWifeDeleteAdminOnly);
        final m = g.marriageById(op.id);
        if (m == null) throw gone;
        if (g.childrenOfMarriage(m).isNotEmpty) {
          throw const ApiException(422, kWifeHasChildren, fieldErrors: {'marriage': [kWifeHasChildren]});
        }
        return false;
      case OpKind.mergePerson:
        adminOnly('غير مصرح لك بهذا الإجراء.');
        final target = op.fields['target_id'] as int;
        if (g.byId(op.id) == null || g.byId(target) == null) throw gone;
        if (op.id == target) throw const ApiException(422, 'اختر سجلين مختلفين للدمج.');
        if (g.isUnder(target, op.id)) {
          throw const ApiException(422, 'لا يمكن الدمج في أحد أفراد ذرية السجل نفسه.');
        }
        return false;
      case OpKind.approveAdd:
        adminOnly('الاعتماد متاح للإدارة العليا فقط.');
        if (g.byId(op.fields['father_id'] as int? ?? op.fields['mother_id'] as int?) == null) {
          throw const ApiException(422, 'الأب لم يعد موجوداً في الشجرة.');
        }
        return false;
      case OpKind.approveEdit:
        adminOnly('الاعتماد متاح للإدارة العليا فقط.');
        if (g.byId(op.id) == null) throw const ApiException(422, 'السجل لم يعد موجوداً (ربما تم دمجه).');
        return false;
      case OpKind.approveWifeAdd:
        adminOnly('الاعتماد متاح للإدارة العليا فقط.');
        if (g.byId(op.fields['husband_id'] as int?) == null) {
          throw const ApiException(422, 'السجل لم يعد موجوداً (ربما تم دمجه).');
        }
        return false;
      case OpKind.approveWifeEdit:
        adminOnly('الاعتماد متاح للإدارة العليا فقط.');
        if (g.marriageById(op.id) == null) throw const ApiException(422, 'السجل لم يعد موجوداً (ربما تم دمجه).');
        return false;
      case OpKind.rejectRequest:
        adminOnly('الاعتماد متاح للإدارة العليا فقط.');
        return false;
      case OpKind.setPrivacy:
        adminOnly('تعديل الإعدادات متاح للإدارة العليا فقط.');
        return false;
      case OpKind.createUser || OpKind.updateUser:
        adminOnly('إدارة المستخدمين متاحة للإدارة العليا فقط.');
        _checkAccount(op);
        return false;
      case OpKind.deleteUser:
        adminOnly('إدارة المستخدمين متاحة للإدارة العليا فقط.');
        if (op.id == _me?.id) {
          throw const ApiException(422, 'لا يمكنك حذف حسابك.', fieldErrors: {'user': ['لا يمكنك حذف حسابك.']});
        }
        return false;
      case OpKind.changePassword:
        return false;
      case OpKind.postEvent:
        if (!role.canDirectEdit) throw const ApiException(403, 'نشر الإشعارات متاح للمشرفين والإدارة.');
        if ((op.fields['title'] as String).isEmpty) throw const ApiException(422, 'يرجى كتابة عنوان للإشعار.');
        return false;
      case OpKind.deleteEvent:
        return false;
      case OpKind.sendSuggestion:
        _checkSuggestion(op.fields);
        return false;
      case OpKind.markSuggestion:
        adminOnly('متابعة المقترحات للإدارة العليا فقط.');
        _checkSuggestion(op.fields);
        return false;
      case OpKind.uploadDocument || OpKind.updateDocument || OpKind.deleteDocument:
        adminOnly(kDocumentsAdminOnly);
        if (op.kind != OpKind.uploadDocument && !_view.documents.any((d) => d.id == op.id)) throw gone;
        _checkDocument(op);
        return false;
      case OpKind.uploadImage || OpKind.deleteImage || OpKind.uploadNarration || OpKind.deleteNarration:
        final p = g.byId(op.personId);
        if (p == null) throw gone;
        final may = canModify(role, p, g, branchRootId: branchRootId);
        if (!may.ok) throw ApiException(403, may.reason!);
        if (!may.direct) {
          throw ApiException(
            403,
            op.kind.record == OpRecord.image
                ? 'رفع صور المصادر متاح للمشرفين والإدارة.'
                : 'رفع المرويات متاح للمشرفين والإدارة.',
          );
        }
        if (op.kind == OpKind.uploadImage) {
          if ((_view.media[p.id]?.images.length ?? 0) >= 20) {
            throw const ApiException(422, 'بلغ هذا السجل الحد الأقصى: 20 صورة.');
          }
          final ext = (op.fields['filename'] as String).split('.').last.toLowerCase();
          if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
            throw const ApiException(422, 'نوع ملف الصورة غير مدعوم.');
          }
        }
        return false;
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
        // A member proposes a wife, or her name (owner, 2026-12-23); the rest
        // stays with direct writers (MarriageWriter::DIRECT_ONLY).
        if (decision.ok && !decision.direct && op.kind == OpKind.updateMarriage && op.fields.keys.any((k) => k != 'wife_name')) {
          throw const ApiException(403, kWifeDirectOnly);
        }
    }
    if (!decision.ok) throw ApiException(403, decision.reason!);
    return !decision.direct;
  }

  /// The server's checks of a suggestion (SuggestionController), by its
  /// messages, with the letters counted as it counts them.
  static void _checkSuggestion(Map<String, dynamic> f) {
    final errors = <String, List<String>>{};
    for (final (field, most, empty, long) in const [
      ('title', Suggestion.maxTitle, 'اكتب عنوان المقترح.', 'عنوان المقترح لا يزيد على 30 حرفاً.'),
      ('body', Suggestion.maxBody, 'اكتب المقترح.', 'المقترح لا يزيد على 400 حرف.'),
      ('reply', Suggestion.maxReply, null, 'الرد لا يزيد على 400 حرف.'),
    ]) {
      if (!f.containsKey(field)) continue;
      final text = ((f[field] as String?) ?? '').trim();
      final why = text.isEmpty ? empty : (Suggestion.letters(text) > most ? long : null);
      if (why != null) errors[field] = [why];
    }
    // Every field at once, as the server answers.
    if (errors.isNotEmpty) throw ApiException(422, errors.values.first.first, fieldErrors: errors);
  }

  /// The server's checks of a document (DocumentController), by its messages.
  void _checkDocument(PendingOp op) {
    final f = op.fields;
    Never refuse(String field, String why) => throw ApiException(422, why, fieldErrors: {field: [why]});
    if (op.kind == OpKind.uploadDocument) {
      final ext = (f['filename'] as String).split('.').last.toLowerCase();
      if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) refuse('file', 'الوثيقة صورة: JPG أو PNG أو WEBP.');
    }
    if (op.kind == OpKind.deleteDocument) return;
    if (op.kind == OpKind.uploadDocument || f.containsKey('title')) {
      final title = ((f['title'] as String?) ?? '').trim();
      if (title.isEmpty) refuse('title', 'اكتب عنوان الوثيقة.');
      if (title.runes.length > FamilyDocument.maxTitle) refuse('title', 'عنوان الوثيقة لا يزيد على 150 حرفاً.');
    }
    if (((f['note'] as String?) ?? '').runes.length > FamilyDocument.maxNote) refuse('note', 'النبذة لا تزيد على 2000 حرف.');
    final g = genealogy;
    if (FamilyDocument.idsOf(f['person_ids']).any((id) => g.byId(id) == null)) {
      refuse('person_ids', 'أحد الأسماء المختارة لم يعد في الشجرة.');
    }
  }

  /// The server's checks of an account (UserController), by its messages.
  void _checkAccount(PendingOp op) {
    final f = op.fields;
    final isNew = op.kind == OpKind.createUser;
    Never refuse(String field, String why) => throw ApiException(422, why, fieldErrors: {field: [why]});
    if ((isNew || f.containsKey('name')) && ((f['name'] as String?) ?? '').trim().isEmpty) {
      refuse('name', 'يرجى إدخال الاسم.');
    }
    if (isNew || f.containsKey('phone')) {
      final phone = normalizePhone(f['phone'] as String?);
      if (phone == null) refuse('phone', 'رقم الهاتف غير صالح.');
      if (_view.users.any((u) => normalizePhone(u.phone) == phone && u.id != op.id)) {
        refuse('phone', 'رقم الهاتف مستخدم لحساب آخر.');
      }
    }
    final old = _view.users.where((u) => u.id == op.id).firstOrNull;
    bool leads(UserAccount u) => u.role == AppRole.superAdmin && u.isActive;
    final leaves = old != null &&
        leads(old) &&
        ((f['role'] ?? AppRole.superAdmin.apiValue) != AppRole.superAdmin.apiValue || f['is_active'] == false);
    if (leaves && !_view.users.any((u) => u.id != op.id && leads(u))) {
      refuse('role', 'لا يمكن إزالة آخر مدير أعلى نشط.');
    }
    if (isNew || AccountRules.fields.any(f.containsKey)) {
      T pick<T>(String k, T now) => f.containsKey(k) ? f[k] as T : now;
      final refusal = AccountRules.refusal(
        role: f['role'] == null ? old!.role : AppRole.fromApi(f['role'] as String),
        linked: pick<int?>('linked_person_id', old?.linkedPersonId),
        viewScope: pick<String?>('view_scope', old?.viewScope) ?? 'all',
        ceiling: pick<int?>('view_root_person_id', old?.viewRootPersonId),
        branch: pick<int?>('view_branch_person_id', old?.viewBranchPersonId),
        branchSent: f.containsKey('view_branch_person_id'),
        g: genealogy,
      );
      if (refusal case (final field, final why)) refuse(field, why);
    }
  }

  Future<_Answer> _send(PendingOp op, {List<int>? bytes, void Function(double progress)? onProgress}) async {
    final f = op.fields;
    final key = op.key;
    switch (op.kind) {
      case OpKind.createPerson:
        return _Answer(person: await repo.createPerson(f, key: key));
      case OpKind.updatePerson:
        return _Answer(person: await repo.updatePerson(op.id, f, op.version, key: key));
      case OpKind.addMarriage:
        final w = await repo.addMarriage(
          f['husband_id'] as int,
          f['wife_name'] as String,
          inside: f['origin_type'] != 'outside',
          wifeId: f['wife_id'] as int?,
          wifeInfo: f['wife_info'] as String?,
          key: key,
        );
        return _Answer(marriage: w.marriage, person: w.queued);
      case OpKind.updateMarriage:
        final w = await repo.updateMarriage(op.id, f, op.version, key: key);
        return _Answer(marriage: w.marriage, person: w.queued);
      case OpKind.addFather:
        return _Answer(
          person: await repo.addFatherOf(
            f['child_id'] as int,
            f['first_name'] as String,
            nickname: f['nickname'] as String?,
            key: key,
          ),
        );
      case OpKind.deletePerson:
        final known = [for (final id in (f['known'] as List).cast<int>()) if (!isLocalId(id)) id];
        return _Answer(message: await repo.deletePerson(op.id, known: known, key: key));
      case OpKind.deleteMarriage:
        return _Answer(message: await repo.deleteMarriage(op.id, key: key));
      case OpKind.mergePerson:
        await repo.merge(op.id, f['target_id'] as int, key: key);
        return const _Answer(message: 'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.');
      case OpKind.approveAdd || OpKind.approveEdit || OpKind.approveWifeAdd || OpKind.approveWifeEdit:
        final (id, warning) = await repo.approve(op.request!, key: key);
        return _Answer(id: id, message: warning ?? 'تم اعتماد الطلب وإضافته للشجرة.');
      case OpKind.rejectRequest:
        await repo.reject(op.id, note: f['note'] as String?, key: key);
        return const _Answer(message: 'تم رفض الطلب.');
      case OpKind.postEvent:
        return _Answer(id: (await repo.postEvent(f, key: key)).id, message: 'تم إرسال إشعار لأعضاء العائلة.');
      case OpKind.deleteEvent:
        await repo.deleteEvent(op.id, key: key);
        return const _Answer(message: 'تم حذف الإشعار.');
      case OpKind.createUser:
        return _Answer(
          id: (await repo.createUser(f, key: key)).id,
          message: 'تم إنشاء الحساب. يدخل صاحبه برقم هاتفه ورمز يصله على واتساب.',
        );
      case OpKind.updateUser:
        await repo.updateUser(op.id, f, key: key);
        return const _Answer(message: 'تم حفظ الحساب.');
      case OpKind.deleteUser:
        await repo.deleteUser(op.id, key: key);
        return const _Answer(message: 'تم حذف المستخدم.');
      case OpKind.setPrivacy:
        final hide = f['hide_sensitive_for_members'] as bool;
        await repo.setHideSensitiveForMembers(hide, key: key);
        return _Answer(message: hide ? 'تم إخفاء البيانات الحساسة.' : 'أصبحت البيانات الحساسة متاحة للأعضاء.');
      // From an outbox of before sign-in by code: there is no password to change any more.
      case OpKind.changePassword:
        return const _Answer(message: 'تم.');
      case OpKind.uploadImage:
        final p = await repo.uploadImage(
          op.personId!,
          bytes!,
          f['filename'] as String,
          f['title'] as String,
          onProgress: onProgress,
          key: key,
        );
        return _Answer(id: p.images.last.id, message: 'تم رفع الصورة.');
      case OpKind.deleteImage:
        await repo.deleteImage(op.personId!, op.id, key: key);
        return const _Answer(message: 'تم حذف الصورة.');
      case OpKind.uploadNarration:
        await repo.uploadNarration(
          op.id,
          bytes!,
          f['filename'] as String,
          f['title'] as String,
          onProgress: onProgress,
          key: key,
        );
        return const _Answer(message: 'تم رفع المروية.');
      case OpKind.deleteNarration:
        await repo.deleteNarration(op.id, key: key);
        return const _Answer(message: 'تم حذف المروية.');
      case OpKind.uploadDocument:
        final d = await repo.uploadDocument(
          bytes!,
          f['filename'] as String,
          {for (final k in const ['title', 'note', 'person_ids']) k: ?f[k]},
          onProgress: onProgress,
          key: key,
        );
        // Shown at once from here, sent now or later: never downloaded back,
        // and on the web read by the link the answer brings.
        if (d.url case final String url) _documentLinks = {..._documentLinks, d.id: (url: url, thumb: d.thumbUrl)};
        if (media.available) await _quietly(() => media.save(d.fileName, bytes));
        return _Answer(id: d.id, message: 'تم رفع الوثيقة.');
      case OpKind.updateDocument:
        await repo.updateDocument(op.id, f, key: key);
        return const _Answer(message: 'تم حفظ الوثيقة.');
      case OpKind.deleteDocument:
        await repo.deleteDocument(op.id, key: key);
        return const _Answer(message: 'تم حذف الوثيقة.');
      case OpKind.sendSuggestion:
        return _Answer(id: (await repo.sendSuggestion(f, key: key)).id, message: 'وصل مقترحك إلى الإدارة.');
      case OpKind.markSuggestion:
        await repo.markSuggestion(op.id, f, key: key);
        return _Answer(
          message: f.containsKey('reply')
              ? 'تم حفظ الرد.'
              : f['status'] == SuggestionStatus.done.apiValue
              ? 'تمت متابعة المقترح.'
              : 'تم.',
        );
    }
  }

  /// Nothing is left to do for [op]: what was to go is gone, or the request got
  /// the same decision from someone else.
  static bool _alreadyDone(PendingOp op, ApiException e) => switch (op.kind) {
    OpKind.deletePerson ||
    OpKind.deleteMarriage ||
    OpKind.deleteEvent ||
    OpKind.deleteImage ||
    OpKind.deleteDocument ||
    OpKind.deleteNarration ||
    OpKind.deleteUser => e.isNotFound,
    OpKind.approveAdd ||
    OpKind.approveEdit ||
    OpKind.approveWifeAdd ||
    OpKind.approveWifeEdit => e.isConflict && e.body?['status'] == RequestStatus.approved.name,
    OpKind.rejectRequest => e.isConflict && e.body?['status'] == RequestStatus.rejected.name,
    _ => false,
  };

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
        if (_alreadyDone(op, e)) {
          // A wife's request names the marriage it made.
          _settle(op, _Answer(id: (e.body?['resulting_marriage_id'] ?? e.body?['resulting_person_id']) as int?));
          await _saveOutbox();
          if (epoch != _epoch) return;
          notifyListeners();
          continue;
        }
        // Any other answer means it was never applied.
        op = op.copyWith(attempted: false);
        final conflict = e.isConflict && op.kind.versioned;
        final tries = conflicts.update(op.key, (n) => n + 1, ifAbsent: () => 1);
        if (conflict && onlyAttempted) {
          // Settled after the sync, against what is there now.
          _outbox.replace(op);
          await _saveOutbox();
          return;
        }
        if (conflict && tries <= 3) {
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

  /// The server took [op]. Until the tree and the lists are read again it stays
  /// laid over them ([_recent]), so that nothing it did flickers back.
  void _settle(PendingOp op, _Answer answer) {
    _packDue = true;
    if (answer.person is Queued) {
      _outbox.sentForReview(op);
      _rebuild();
      return;
    }
    final (id, version) = switch (answer) {
      _Answer(person: Applied(:final person)) => (person.id, person.version),
      _Answer(marriage: final Marriage m) => (m.id, m.version),
      _ => (answer.id ?? op.id, null),
    };
    // An answer lost earlier may describe a record changed or deleted since,
    // which a delta no longer mentions: read the whole tree after this one.
    if (op.attempted && (op.kind.record == OpRecord.person || op.kind.record == OpRecord.marriage)) {
      _needsFullReload = true;
    }
    if (op.id != id) {
      _aliases[op.id] = id;
      if (_selectedId == op.id) _selectedId = id;
    }
    _outbox.sent(op, id: id, version: version);
    final answered = answer.marriage != null || (answer.person is Applied && op.kind != OpKind.addFather);
    _recent.add((op: op.renumbered(op.id, id), rows: !answered));
    if (op.kind == OpKind.deletePerson) {
      // Their pictures have no one to belong to.
      final gone = {op.id, ...(op.fields['known'] as List).cast<int>()};
      unawaited(_removeFiles(_outbox.discardWhere((o) => o.kind.media && gone.contains(o.personId))));
    }
    _absorb(answer);
    _rebuild();
  }

  /// The record changed on the server since [op] was made. When the fields it
  /// sets still hold what the user saw, only the version is brought up to date;
  /// when someone changed the same field, the user decides.
  Future<void> _reconcile(PendingOp op) async {
    final Map<String, dynamic> now;
    final int version;
    if (op.kind.record == OpRecord.person) {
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

  Future<void> _saving = Future.value();

  /// The private values already in the secure storage.
  Map<String, dynamic> _savedSecrets = const {};

  /// Writes the outbox as it is now, after any save before it. The private
  /// values go in first and come out last, so that the file never names one
  /// that is not there.
  Future<void> _saveOutbox() {
    final file = _outboxFile, vault = _secretsFile;
    final plain = _outbox.isEmpty ? null : _outbox.toJson();
    final secrets = _outbox.secrets();
    final turn = _saving.then((_) async {
      // Another account signed in meanwhile: what it holds is not known here.
      final mine = identical(vault, _secretsFile);
      final held = mine ? _savedSecrets : const <String, dynamic>{};
      final fresh = secrets.entries.any((e) => jsonEncode(held[e.key]) != jsonEncode(e.value));
      if (fresh) await vault.write({...held, ...secrets});
      await (plain == null ? file.clear() : file.write(plain));
      if (held.keys.any((k) => !secrets.containsKey(k))) {
        await (secrets.isEmpty ? vault.clear() : vault.write(secrets));
      }
      if (mine && identical(vault, _secretsFile)) _savedSecrets = secrets;
    });
    _saving = turn.catchError((_) {});
    return turn;
  }

  /// Whether sending a refused write again can end differently.
  static bool canRetry(PendingOp op) => op.error != PendingOp.lostSecret && op.kind != OpKind.changePassword;

  /// Sends a refused write again. After a conflict this keeps the user's value
  /// over the one shown as the current one; a deletion takes in the branch as
  /// it is now.
  Future<void> retryUnsent(String key) async {
    final op = _outbox.byKey(key);
    if (op == null || !canRetry(op)) return;
    _outbox.replace(
      op.copyWith(
        error: () => null,
        current: () => null,
        before: op.current,
        fields: op.kind == OpKind.deletePerson ? {'known': branchIds(op.id).toList()} : null,
      ),
    );
    await _outboxChanged();
    await refresh();
  }

  /// Drops a write that was never accepted, with everything that hangs on it.
  Future<void> discardUnsent(String key) async {
    final dropped = _outbox.discard(key);
    await _outboxChanged();
    await _removeFiles(dropped);
  }

  /// How many writes [discardUnsent] would drop with [key] (itself included).
  int unsentWith(String key) => _outbox.withDependents(key).length;

  Future<void> _outboxChanged() async {
    _rebuild();
    notifyListeners();
    await _saveOutbox();
  }

  /// Whether [deviceCard] lacks something the server has and this account may
  /// see (a device that has not synced since it began to keep it).
  bool get cardIncomplete => _pack == null || (showSensitive && !_pack!.hasPrivate);

  /// The person card from what is on the device, for when the server cannot be
  /// asked: the tree row, the private fields, the pictures and the recording,
  /// with what was done here and not sent, and the permissions by the server's
  /// own rules. A private field that is not known counts as masked, so an edit
  /// cannot erase it.
  Person? deviceCard(int id) {
    final g = genealogy;
    final p = g.byId(id);
    if (p == null) return null;
    final private = _view.private[p.id] ?? const {};
    final known = (showSensitive && (_pack?.hasPrivate ?? false)) || _outbox.creationOf(p.id) != null;
    final update = canModify(role, p, g, branchRootId: branchRootId);
    final child = canAddChild(role, p, g, branchRootId: branchRootId);
    final files = _view.media[p.id];
    final recording = files?.narration;
    return withFiles(
      p.copyWith(
        phone: private['phone'],
        nationalId: private['national_id'],
        masked: {
          ...p.masked,
          for (final f in const ['phone', 'national_id'])
            if (!known && !private.containsKey(f)) f,
        }.toList(),
        audioTitle: recording?.title,
        audioDuration: recording == null ? null : Person.duration(recording.durationSec),
        images: files?.images ?? const [],
        can: PersonCan(update: update.ok, direct: update.direct, addChild: child.ok, reason: update.reason),
      ),
    );
  }

  /// [card] with the paths of the files that are on this device, so that they
  /// are read from here whether or not there is a connection.
  Person withFiles(Person card) {
    final n = _view.media[card.id]?.narration;
    return card.copyWith(
      narrationPath: switch (n) {
        // Another title: it was replaced since, and the copy is the old one.
        null => null,
        _ when n.title != card.audioTitle => null,
        NarrationInfo(file: final String file) => _unsentFiles.pathOf(file),
        _ => media.pathOf(n.fileName(card.id)),
      },
      images: [
        for (final i in card.images)
          i.file == null
              ? i.withPath(media.pathOf(i.fileName), thumbPath: media.pathOf(i.thumbName))
              : i.withPath(_unsentFiles.pathOf(i.file!)),
      ],
    );
  }

  /// The export file made from what is on the device: its name and content, as
  /// the server would make it for this account.
  (String, String) exportFile(String format) {
    if (cardIncomplete) throw const ApiException(0, ApiException.connection);
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final name = '$kExportName${now.year}-${two(now.month)}-${two(now.day)}';
    if (format == 'gedcom') {
      return ('$name.ged', exportGedcom(_persons.values, _marriages.values, includeSensitive: showSensitive));
    }
    final people = [for (final p in _persons.values) p.copyWith(phone: _view.private[p.id]?['phone'])];
    return ('$name.json', exportJson(people, includeSensitive: showSensitive, now: now));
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

  /// Adds a new father above [childId] (who has none). Super admin only.
  Future<StoreResult> addFatherOf(int childId, String name, {String? nickname}) {
    if (name.trim().isEmpty) {
      return Future.value(const StoreResult(false, 'يرجى إدخال الاسم.'));
    }
    return _write(
      () async => (await _submit(
        OpKind.addFather,
        fields: {'child_id': childId, 'first_name': name.trim(), 'nickname': nickname},
      )).person!,
      selectNew: true,
    );
  }

  /// Like [_write], for what comes back with a message and no person.
  Future<StoreResult> _do(Future<_Answer> Function() submit) async {
    try {
      final answer = await submit();
      if (!answer.local) await refresh();
      return StoreResult(true, answer.message!);
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
  }

  /// Deletes [id] with its whole branch. Super admin only. The server is told
  /// whom the branch held here, and refuses when someone was added to it since.
  /// People added here and never sent are simply dropped.
  Future<StoreResult> deletePerson(int id) async {
    id = _aliases[id] ?? id;
    final branch = branchIds(id);
    final creations = [for (final p in branch) _outbox.creationOf(p)];
    if (creations.every((o) => o != null && o.kind == OpKind.createPerson && !o.attempted)) {
      await discardUnsent(creations.first!.key);
      final n = branch.length;
      return StoreResult(true, n == 1 ? 'تم حذف الاسم وكل بياناته.' : 'تم حذف الاسم وذريته ($n) وكل بياناتهم.');
    }
    return _do(() => _submit(OpKind.deletePerson, id: id, fields: {'known': branch.toList()}));
  }

  /// Whether deleting [m] takes her own record with her.
  bool wifeRecordGoes(Marriage m) => m.wifeId != null && _view.lonelyWife(m.wifeId!, m.id);

  /// Deletes the wife [m], who has no children (super admin; owner,
  /// 2026-12-26: «اجعل الحذف للزوجة الغير مرتبطة بابناء فقط»). Her own record
  /// goes with her when it was hers alone (FamilyView.lonelyWife). One added
  /// here and never sent is simply not sent, with such a record.
  Future<StoreResult> deleteWife(Marriage m) async {
    const done = 'تم حذف الزوجة.';
    final id = _aliases[m.id] ?? m.id;
    final wifeId = m.wifeId == null ? null : _aliases[m.wifeId] ?? m.wifeId;
    final creation = _outbox.creationOf(id);
    if (creation != null && !creation.attempted && creation.kind == OpKind.addMarriage) {
      if (role != AppRole.superAdmin) return const StoreResult(false, kWifeDeleteAdminOnly);
      if (genealogy.marriageById(id) case final shown? when genealogy.childrenOfMarriage(shown).isNotEmpty) {
        return const StoreResult(false, kWifeHasChildren);
      }
      final lonely = wifeId != null && _view.lonelyWife(wifeId, id);
      await discardUnsent(creation.key);
      final record = lonely ? _outbox.creationOf(wifeId) : null;
      if (record != null && !record.attempted && record.kind == OpKind.createPerson) {
        await discardUnsent(record.key);
      }
      return const StoreResult(true, done);
    }
    return _do(() => _submit(OpKind.deleteMarriage, id: id, fields: {'wife_name': m.wifeName, 'wife_id': ?wifeId}));
  }

  /// Folds [duplicateId] into [targetId]. Super admin only.
  Future<StoreResult> mergePersons(int duplicateId, int targetId) async {
    final dup = _aliases[duplicateId] ?? duplicateId;
    if (_outbox.ops.any((o) => o.kind.media && o.personId == dup)) {
      return const StoreResult(false, 'للسجل المكرر صور أو مروية لم تُرسل بعد. ادمجه بعد إرسالها.');
    }
    return _do(() => _submit(OpKind.mergePerson, id: dup, fields: {'target_id': targetId}));
  }

  /// Accepts a member's proposal into the tree. Super admin only.
  Future<StoreResult> approve(ChangeRequestItem r) => _do(
    () => _submit(
      switch (r.kind) {
        RequestKind.add => OpKind.approveAdd,
        RequestKind.edit => OpKind.approveEdit,
        RequestKind.wifeAdd => OpKind.approveWifeAdd,
        RequestKind.wifeEdit => OpKind.approveWifeEdit,
      },
      id: switch (r.kind) {
        RequestKind.add || RequestKind.wifeAdd => null,
        RequestKind.edit => r.personId,
        RequestKind.wifeEdit => r.payload['marriage_id'] as int?,
      },
      fields: switch (r.kind) {
        RequestKind.wifeAdd => {...r.payload, 'husband_id': r.personId},
        RequestKind.wifeEdit => {for (final e in r.payload.entries) if (e.key != 'marriage_id') e.key: e.value},
        _ => r.payload,
      },
      request: r.id,
    ),
  );

  Future<StoreResult> reject(ChangeRequestItem r, {String? note}) =>
      _do(() => _submit(OpKind.rejectRequest, id: r.id, fields: {'note': note}));

  /// Whether ordinary members see phones and where the living are. Super admin only.
  Future<StoreResult> setHideSensitive(bool hide) =>
      _do(() => _submit(OpKind.setPrivacy, fields: {'hide_sensitive_for_members': hide}));

  /// Creates an account, or saves what [fields] changes in [account]. Throws
  /// [ApiException] so that the form can show the error in place.
  Future<String> saveAccount(UserAccount? account, Map<String, dynamic> fields) async {
    // One form for every number, as the server keeps it.
    if (fields['phone'] case final String phone) fields = {...fields, 'phone': normalizePhone(phone) ?? phone};
    if (account != null) {
      final now = <String, dynamic>{
        'name': account.name,
        'phone': account.phone,
        'role': account.role.apiValue,
        'linked_person_id': account.linkedPersonId,
        'view_scope': account.viewScope,
        'view_root_person_id': account.viewRootPersonId,
        'view_branch_person_id': account.viewBranchPersonId,
        'is_active': account.isActive,
        'simple_ui': account.simpleUi,
      };
      fields = {
        for (final e in fields.entries)
          if (!now.containsKey(e.key) || now[e.key] != e.value) e.key: e.value,
      };
      if (fields.isEmpty) return 'لا توجد تغييرات للحفظ.';
    }
    final answer = await _submit(
      account == null ? OpKind.createUser : OpKind.updateUser,
      id: account?.id,
      fields: fields,
    );
    if (!answer.local) await refresh();
    return answer.message!;
  }

  /// Adds a source picture to [personId]; [onProgress] follows a direct upload.
  Future<StoreResult> uploadImage(
    int personId,
    List<int> bytes,
    String filename,
    String title, {
    void Function(double progress)? onProgress,
  }) => _do(
    () => _submit(
      OpKind.uploadImage,
      fields: {'person_id': personId, 'title': title, 'filename': filename},
      bytes: bytes,
      onProgress: onProgress,
    ),
  );

  Future<StoreResult> deleteImage(int personId, int imageId) =>
      _dropOr(imageId, 'تم حذف الصورة.', OpKind.deleteImage, {'person_id': personId});

  /// A super admin adds one of «الوثائق والمصادر»: its picture, what it is
  /// ([title], [note]) and the persons it names.
  Future<StoreResult> uploadDocument(
    List<int> bytes,
    String filename, {
    required String title,
    String? note,
    List<int> personIds = const [],
    void Function(double progress)? onProgress,
  }) => _do(
    () => _submit(
      OpKind.uploadDocument,
      fields: {'title': title, 'note': ?note, 'person_ids': personIds, 'filename': filename},
      bytes: bytes,
      onProgress: onProgress,
    ),
  );

  /// [fields]: any of `title`, `note` and `person_ids`.
  Future<StoreResult> updateDocument(int id, Map<String, dynamic> fields) =>
      _do(() => _submit(OpKind.updateDocument, id: id, fields: fields));

  /// The title only names it here, among what waits to be sent.
  Future<StoreResult> deleteDocument(int id) =>
      _dropOr(id, 'تم حذف الوثيقة.', OpKind.deleteDocument, {'title': ?documentById(id)?.title});

  /// Sets the recording of [personId], in place of any before it.
  Future<StoreResult> uploadNarration(
    int personId,
    List<int> bytes,
    String filename,
    String title, {
    void Function(double progress)? onProgress,
  }) => _do(
    () => _submit(
      OpKind.uploadNarration,
      id: personId,
      fields: {'title': title, 'filename': filename},
      bytes: bytes,
      onProgress: onProgress,
    ),
  );

  Future<StoreResult> deleteNarration(int personId) async {
    final id = _aliases[personId] ?? personId;
    final waiting = _outbox.ops
        .where((o) => o.kind == OpKind.uploadNarration && o.id == id && !o.attempted && !o.refused)
        .firstOrNull;
    if (waiting != null) {
      await discardUnsent(waiting.key);
      // What is left is the one on the server, or nothing.
      if (_view.media[id]?.narration == null) return const StoreResult(true, 'تم حذف المروية.');
    }
    return _do(() => _submit(OpKind.deleteNarration, id: id, fields: const {}));
  }

  /// Deletes the record [id]; one made here and never sent is simply dropped.
  /// Deletes [account] (owner, 2026-12-23): stopped and signed out on every
  /// device, out of the list; the tree is not touched. One registered here and
  /// not sent yet is simply not sent.
  Future<StoreResult> deleteAccount(UserAccount account) =>
      _dropOr(account.id, 'تم حذف المستخدم.', OpKind.deleteUser, {'name': account.name});

  Future<StoreResult> _dropOr(int id, String done, OpKind kind, Map<String, dynamic> fields) async {
    final creation = _outbox.creationOf(_aliases[id] ?? id);
    if (creation != null && !creation.attempted) {
      await discardUnsent(creation.key);
      return StoreResult(true, done);
    }
    return _do(() => _submit(kind, id: id, fields: fields));
  }

  Future<Marriage> addMarriage({
    required int husbandId,
    required String wifeName,
    required String originType,
    int? wifeId,
    String? wifeInfo,
  }) async {
    final answer = await _submit(
      OpKind.addMarriage,
      fields: {
        'husband_id': husbandId,
        'wife_name': wifeName,
        'origin_type': originType == Marriage.insideLabel ? 'inside' : 'outside',
        'wife_id': ?wifeId,
        'wife_info': ?wifeInfo,
      },
    );
    notifyListeners();
    return answer.marriage!;
  }

  /// Adds a wife to [husbandId] from the family editor: at once for a direct
  /// writer, for approval for a member (owner, 2026-12-23).
  Future<StoreResult> addWife({
    required int husbandId,
    required String wifeName,
    required String originType,
    int? wifeId,
    String? wifeInfo,
  }) async {
    try {
      final answer = await _submit(
        OpKind.addMarriage,
        fields: {
          'husband_id': husbandId,
          'wife_name': wifeName,
          'origin_type': originType == Marriage.insideLabel ? 'inside' : 'outside',
          'wife_id': ?wifeId,
          'wife_info': ?wifeInfo,
        },
      );
      if (answer.person case final Queued q) {
        await _afterWrite(q);
        return StoreResult(true, q.message, queued: true);
      }
      notifyListeners();
      return StoreResult(true, answer.local ? kSavedOnDevice : 'تمت إضافة الزوجة «$wifeName».');
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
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

  /// What is written about the wife of [m]: in her record when she has one.
  Future<StoreResult> setWifeInfo(Marriage m, String info) async {
    var text = info.trim();
    if (m.wifeId case final int id) {
      final saved = await setBio(id, text);
      if (!saved.ok || saved.queued || m.wifeInfo == null) return saved;
      // An app older than this text made her record and left it here: it is in
      // the record now, so this copy goes.
      text = '';
    }
    if ((m.wifeInfo ?? '').trim() == text) return const StoreResult(true, 'لا توجد تغييرات للحفظ.');
    try {
      if ((await _updateMarriage(m, {'wife_info': text.isEmpty ? null : text})).local) return const StoreResult(true, kSavedOnDevice);
      await refresh();
      return const StoreResult(true, 'تم حفظ التعديلات.');
    } on ApiException catch (e) {
      await refresh();
      return StoreResult(false, _firstError(e));
    }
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
      final answer = await _updateMarriage(m, {'wife_name': text});
      // A member's goes for approval, which renames her record too (MarriageWriter).
      if (answer.person case final Queued q) {
        await _afterWrite(q);
        return StoreResult(true, q.message, queued: true);
      }
      var local = answer.local;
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

  /// Corrects the name of [p]. A daughter's name is written a second time where
  /// she is a wife («خديجة بنت عبدالعزيز»): its first part is corrected with it.
  Future<StoreResult> renamePerson(Person p, String name) async {
    final text = name.trim();
    final old = p.firstName;
    if (text.isEmpty) return const StoreResult(false, 'يرجى إدخال الاسم الأول.');
    if (text == old) return const StoreResult(true, 'لا توجد تغييرات للحفظ.');
    final bool local;
    try {
      final r = await _updatePerson(genealogy.byId(p.id) ?? p, {'first_name': text});
      if (r is! Applied) {
        await _afterWrite(r);
        return StoreResult(true, r.message, queued: r is Queued);
      }
      local = r.local;
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
    bool begins(String whole, String part) => whole == part || whole.startsWith('$part ');
    String? error;
    for (final m in genealogy.marriagesOfWife(p.id)) {
      if (!begins(m.wifeName, old) || begins(m.wifeName, text)) continue;
      try {
        await _updateMarriage(m, {'wife_name': text + m.wifeName.substring(old.length)});
      } on ApiException catch (e) {
        error ??= _firstError(e);
      }
    }
    if (!local) await refresh();
    if (error != null) return StoreResult(false, 'تم تعديل الاسم إلى «$text»، ولم يتغيّر في أسرة زوجها: $error');
    return StoreResult(true, local ? kSavedOnDevice : 'تم تعديل الاسم إلى «$text».');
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
  /// (super admin only, like any person with no parent), then links it. What
  /// was written about her moves into it.
  Future<StoreResult> createWifeRecord(Marriage m, {required bool alive}) async {
    try {
      final husband = genealogy.byId(m.husbandId);
      final draft = Person(
        id: 0,
        firstName: m.wifeName.trim(),
        gender: Gender.female,
        isAlive: alive,
        bio: m.wifeInfo,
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
      final link = {'wife_id': r.person.id, if (m.wifeInfo != null) 'wife_info': null};
      if ((await _updateMarriage(m, link)).local) return const StoreResult(true, kSavedOnDevice);
      await refresh();
      return StoreResult(true, 'تم تسجيل «${m.wifeName}» ${alive ? 'على قيد الحياة' : 'متوفاة'}.');
    } on ApiException catch (e) {
      return StoreResult(false, _firstError(e));
    }
  }

  /// Records [kids] (children of the husband of marriage [marriageId]) as born
  /// of that marriage: one write per child, then one sync. Nobody under them is
  /// written: they hang on their own father and go with him. A mother recorded
  /// on the child himself would outlive the move, so she goes.
  Future<StoreResult> assignToMarriage(Iterable<Person> kids, int marriageId) => _updateEach([
    for (final k in kids)
      if (genealogy.byId(k.id) case final p? when p.marriageId != marriageId)
        (p, {'marriage_id': marriageId, if (p.motherId != null) 'mother_id': null}),
  ], (n) => 'تم ربط الأبناء بأمهم ($n).');

  /// The record typed again for [p] under his own mother: a child of the same
  /// name and status with nothing in it and nobody under it. Null when there is
  /// none, or when this device cannot tell that it is empty.
  Person? emptyCopyOf(Person p) {
    final g = genealogy;
    final m = g.marriageById(p.marriageId);
    if (m == null) return null;
    final name = normalizeArabic(p.firstName);
    return g.childrenOfMarriage(m).where((c) {
      if (c.id == p.id || c.gender != p.gender || c.isAlive != p.isAlive || normalizeArabic(c.firstName) != name) return false;
      if (g.descendantCount(c.id) > 0 || g.marriagesOf(c.id).isNotEmpty || g.marriagesOfWife(c.id).isNotEmpty) return false;
      final card = deviceCard(c.id)!;
      return !card.isMasked('phone') &&
          !card.isMasked('national_id') &&
          !card.hasNarration &&
          card.images.isEmpty &&
          [
            card.nickname, card.bio, card.phone, card.nationalId, //
            card.birthYear, card.deathYear, card.birthPlace, card.currentPlace, card.burialPlace,
          ].every((v) => v == null || '$v'.trim().isEmpty);
    }).firstOrNull;
  }

  Future<StoreResult> postEvent({
    required EventType type,
    required String title,
    String details = '',
    DateTime? date,
  }) {
    String two(int n) => '$n'.padLeft(2, '0');
    return _do(
      () => _submit(
        OpKind.postEvent,
        fields: {
          'type': type.apiValue,
          'title': title.trim(),
          'details': details,
          if (date != null) 'event_date': '${date.year}-${two(date.month)}-${two(date.day)}',
        },
      ),
    );
  }

  Future<StoreResult> removeEvent(int id) => _dropOr(id, 'تم حذف الإشعار.', OpKind.deleteEvent, const {});

  /// «مقترحاتي» (owner, 2026-12-23): a title and a suggestion to the
  /// administration. Throws [ApiException] so that the form can show the
  /// error in place.
  Future<String> sendSuggestion({required String title, required String body}) async {
    final answer = await _submit(OpKind.sendSuggestion, fields: {'title': title.trim(), 'body': body.trim()});
    if (!answer.local) await refresh();
    return answer.message!;
  }

  /// «مقترحات الأعضاء»: [id] was opened (read), followed up ([done]), or
  /// answered ([reply]; an empty one takes the answer away).
  Future<StoreResult> markSuggestion(int id, {bool done = false, String? reply}) => _do(
    () => _submit(
      OpKind.markSuggestion,
      id: id,
      fields: {
        if (done) 'status': SuggestionStatus.done.apiValue,
        if (!done && reply == null) 'status': SuggestionStatus.read.apiValue,
        if (reply != null) 'reply': reply.trim(),
      },
    ),
  );

  // ---- Cache ----

  Future<void> _persist() async {
    if (_version == null) return;
    unawaited(_saveSelection());
    await cache.write({
      'format': cacheFormat,
      'owner': _owner,
      'version': _version,
      if (_scope case final scope?) 'scope': scope.toApi(),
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
    _takeScope(TreeScopeInfo.maybe(j['scope']));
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

/// What a write came back with: a person's result, a marriage, or the id of
/// another record it made, and what to tell the user.
class _Answer {
  const _Answer({this.person, this.marriage, this.id, this.message, this.local = false});
  final WriteResult? person;
  final Marriage? marriage;
  final int? id;
  final String? message;

  /// Kept on the device instead of reaching the server.
  final bool local;
}
