import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_exception.dart';
import '../data/media_store.dart';
import '../data/repositories/snapshot_cache.dart';
import '../models/app_role.dart';
import '../models/me.dart';
import '../state/outbox.dart' show PendingOp;
import 'chat_chime.dart';
import 'chat_models.dart';
import 'chat_repository.dart';

/// One chat write waiting on this device: a message, a deletion, a clearing.
class ChatOp {
  ChatOp({
    String? key,
    required this.kind,
    this.room,
    this.body = '',
    this.voiceFile,
    this.voiceName,
    this.voiceMs,
    this.ids = const [],
    this.userId,
    DateTime? at,
    this.refused,
  }) : key = key ?? PendingOp.newKey(),
       at = at ?? DateTime.now();

  /// Its `Idempotency-Key`, repeated on every try.
  final String key;

  /// send | delete | deleteMany | clearThread | clearAll
  final String kind;

  /// [ChatRoomKey.id] of a message.
  final String? room;
  final String body;

  /// The recording: its name among the unsent files, and the name sent.
  final String? voiceFile;
  final String? voiceName;
  final int? voiceMs;
  final List<int> ids;
  final int? userId;
  final DateTime at;

  /// Why the server refused it: it waits for the user.
  String? refused;

  /// What the server answered (how many were deleted).
  int? result;

  Map<String, dynamic> toJson() => {
    'key': key,
    'kind': kind,
    'room': room,
    'body': body,
    'voice_file': voiceFile,
    'voice_name': voiceName,
    'voice_ms': voiceMs,
    'ids': ids,
    'user_id': userId,
    'at': at.toUtc().toIso8601String(),
    'refused': refused,
  };

  factory ChatOp.fromJson(Map<String, dynamic> j) => ChatOp(
    key: j['key'] as String,
    kind: j['kind'] as String,
    room: j['room'] as String?,
    body: (j['body'] as String?) ?? '',
    voiceFile: j['voice_file'] as String?,
    voiceName: j['voice_name'] as String?,
    voiceMs: (j['voice_ms'] as num?)?.toInt(),
    ids: [for (final i in (j['ids'] as List? ?? const [])) (i as num).toInt()],
    userId: (j['user_id'] as num?)?.toInt(),
    at: DateTime.tryParse('${j['at']}')?.toLocal(),
    refused: j['refused'] as String?,
  );
}

/// المحادثات on the device: the rooms, the conversations and what waits,
/// ported from the chat of the العدايل app.
///
/// Kept apart from [FamilyStore]: the chat is polled every second or two and
/// must not wake the tree's screens. Everything works offline: the rooms read
/// last are kept in the vault, and what is written without a connection
/// (messages, recordings, deletions) waits here and is sent in order, each
/// with its own `Idempotency-Key`.
class ChatStore extends ChangeNotifier {
  ChatStore({
    this.repo,
    SnapshotCache? cache,
    SnapshotCache? vault,
    this.media = const NoMediaStore(),
    this.chime = const ChatChime(),
  }) : cache = cache ?? MemorySnapshotCache(),
       vault = vault ?? MemorySnapshotCache();

  /// Null: the chat is off (tests that do not use it).
  final ChatRepository? repo;

  /// Plain: the read marks.
  final SnapshotCache cache;

  /// Private: the rooms and the unsent messages.
  final SnapshotCache vault;
  final MediaStore media;
  final ChatChime chime;

  /// A room is re-read from this many messages back now and then, so that a
  /// deletion is seen.
  static const revisit = 40;

  /// The newest messages of a room kept on the device.
  static const keep = 200;

  int _epoch = 0;
  int? _account;
  AppRole? _role;
  String _myName = '';

  late SnapshotCache _marksFile = cache.named('chat_marks_0');
  late SnapshotCache _roomsFile = vault.named('chat_0');
  late SnapshotCache _outboxFile = vault.named('chat_outbox_0');
  late MediaStore _voices = media.named('chat_voice_0');
  late MediaStore _unsent = media.named('chat_unsent_0');

  /// Recordings not sent yet, where there are no files (the web).
  final Map<String, List<int>> _memVoices = {};

  ChatMarks _marks = ChatMarks();
  ChatUnread _unread = const ChatUnread();
  int? _seenCount;
  bool _offline = false;
  bool _polling = false;

  final Map<ChatRoomKey, List<ChatMessage>> _rooms = {};
  final Map<ChatRoomKey, String> _roomErrors = {};
  List<BoardThread>? _board;
  List<DirectThread>? _direct;
  List<ChatPeer>? _peers;
  String? _listsError;
  int _listsAt = -1;

  List<ChatOp> _ops = [];
  Future<void>? _flushing;
  String? _throttledKey;
  String? _throttled;

  /// The chat screen is on the screen: no sound, and its rooms are read.
  bool screenOpen = false;

  bool get enabled => repo != null && _account != null;
  int? get account => _account;
  bool get isStaff => _role == AppRole.superAdmin;
  String get myName => _myName;
  bool get offline => _offline;
  ChatUnread get unread => _unread;
  ChatMarks get marks => _marks;
  List<BoardThread>? get board => _board == null ? null : _withClears(_board!);
  List<DirectThread>? get direct => _direct;
  List<ChatPeer>? get peers => _peers;
  String? get listsError => _listsError;
  List<ChatOp> get ops => List.unmodifiable(_ops);
  bool get hasUnsent => _ops.any((o) => o.refused == null);

  // ---- The account ----

  /// Opens the chat of [me]: his marks, the rooms kept from last time and
  /// what he wrote without a connection.
  Future<void> attach(Me? me) async {
    if (repo == null || me == null) return;
    _myName = me.name;
    if (me.id == _account && me.role == _role) return;
    final epoch = ++_epoch;
    _reset();
    _account = me.id;
    _role = me.role;
    _marksFile = cache.named('chat_marks_${me.id}');
    _roomsFile = vault.named('chat_${me.id}');
    _outboxFile = vault.named('chat_outbox_${me.id}');
    _voices = media.named('chat_voice_${me.id}');
    _unsent = media.named('chat_unsent_${me.id}');
    final marks = await _quietly(_marksFile.read);
    final saved = await _quietly(_roomsFile.read);
    final outbox = await _quietly(_outboxFile.read);
    await _quietly(_voices.open);
    await _quietly(_unsent.open);
    if (epoch != _epoch) return;
    _marks = ChatMarks.fromJson(marks);
    _restore(saved);
    _ops = [
      for (final o in (outbox?['ops'] as List? ?? const []))
        if (o is Map) ChatOp.fromJson(o.cast<String, dynamic>()),
    ];
    notifyListeners();
    unawaited(poll());
    unawaited(_warm(me.id, epoch));
  }

  /// What is read first is on the device before it is opened, so a first
  /// visit without a connection still shows المجلس, his thread with the
  /// administration and his conversations (the owner's rule: all of it offline).
  Future<void> _warm(int me, int epoch) async {
    try {
      if (!hasRoom(const ChatRoomKey.hall())) await loadRoom(const ChatRoomKey.hall());
      if (epoch != _epoch) return;
      if (!isStaff && !hasRoom(ChatRoomKey.board(me))) await loadRoom(ChatRoomKey.board(me));
      if (epoch != _epoch) return;
      if (_board == null) await loadLists();
    } catch (_) {
      // Opening the room reads it again.
    }
  }

  /// Signing out: nothing of the conversations stays on the device but what
  /// was written and not sent yet (and the read marks, which are only numbers).
  Future<void> clear() async {
    _epoch++;
    final rooms = _roomsFile;
    final voices = _voices;
    _reset();
    _account = null;
    _role = null;
    notifyListeners();
    await _quietly(rooms.clear);
    await _quietly(() => voices.keepOnly(const {}));
  }

  void _reset() {
    _marks = ChatMarks();
    _marksRev++;
    _again = false;
    _unread = const ChatUnread();
    _seenCount = null;
    _offline = false;
    _rooms.clear();
    _roomErrors.clear();
    _board = null;
    _direct = null;
    _peers = null;
    _listsError = null;
    _listsAt = -1;
    _ops = [];
    _flushing = null;
    _memVoices.clear();
    _throttled = null;
    _throttledKey = null;
  }

  // ---- What waits (the bell) ----

  /// One tick of the bell: sends what waits, then counts what is new.
  Future<void> poll() async {
    final r = repo;
    if (r == null || _account == null || _polling) return;
    _polling = true;
    final epoch = _epoch;
    try {
      if (hasUnsent) await flush();
      if (epoch != _epoch) return;
      final rev = _marksRev;
      final u = await r.unread(_marks);
      if (epoch != _epoch) return;
      // Counted against marks that have risen since: it would bring back what
      // was just read. Ask again instead.
      if (rev != _marksRev) {
        _again = true;
        return;
      }
      final before = _seenCount;
      _seenCount = u.count;
      if (chime.shouldRing(before, u.count, suppressed: screenOpen)) unawaited(chime.play());
      final changed = _sig(u) != _sig(_unread) || _offline;
      final listsStale = u.newestId != _listsAt;
      _unread = u;
      _offline = false;
      if (changed) {
        _saveSoon();
        notifyListeners();
      }
      if (listsStale && (_board != null || _direct != null)) unawaited(loadLists());
    } on ApiException catch (e) {
      if (epoch == _epoch && e.isNetwork && !_offline) {
        _offline = true;
        notifyListeners();
      }
    } catch (_) {
      // A bad answer is not a reason to stop the bell.
    } finally {
      _polling = false;
      if (_again && epoch == _epoch) {
        _again = false;
        unawaited(poll());
      }
    }
  }

  /// Raised whenever a mark moves, so that a count asked for before it is not
  /// laid over the newer one.
  int _marksRev = 0;
  bool _again = false;

  /// المحادثات was opened: the tab's circle goes (owner, 2026-12-21: «اريدك ان
  /// تجعلها تختفي عن الشخص الذي يفتح المحادثات»). It counts again only what
  /// comes after; each room keeps its own count until it is read.
  void markSeen() {
    final newest = _unread.newestId;
    if (_account == null || newest <= _marks.read) return;
    _marks.read = newest;
    _marksRev++;
    unawaited(_quietly(() => _marksFile.write(_marks.toJson())));
    final u = _unread;
    _unread = ChatUnread(newestId: u.newestId, hall: u.hall, board: u.board, direct: u.direct);
    _seenCount = 0;
    notifyListeners();
  }

  static String _sig(ChatUnread u) => '${u.count}|${u.hall}|${u.newestId}|${u.board}|${u.direct}';

  /// [room] was read up to [newest]: the marks rise and its count goes.
  void markRoomRead(ChatRoomKey room, int newest) {
    if (newest <= 0 || _account == null || newest >= kPendingIdBase) return;
    if (!_marks.mark(room, newest)) return;
    _marksRev++;
    unawaited(_quietly(() => _marksFile.write(_marks.toJson())));
    final u = _unread;
    final board = {...u.board};
    final direct = {...u.direct};
    var hall = u.hall;
    var gone = 0;
    switch (room.room) {
      case 'hall':
        gone = hall;
        hall = 0;
      case 'board':
        gone = board.remove(room.withId ?? _account) ?? 0;
      case 'direct':
        gone = direct.remove(room.withId) ?? 0;
    }
    _unread = ChatUnread(
      count: (u.count - gone).clamp(0, 999),
      newest: u.newest,
      newestId: u.newestId,
      hall: hall,
      board: board,
      direct: direct,
    );
    _seenCount = _unread.count;
    notifyListeners();
    unawaited(poll());
  }

  // ---- Rooms ----

  bool hasRoom(ChatRoomKey room) => _rooms.containsKey(room);
  String? roomError(ChatRoomKey room) => _roomErrors[room];

  /// The room as it shows: the server's messages with what waits laid over
  /// them (deleted at once, cleared at once, new ones at the end).
  List<ChatMessage> messagesOf(ChatRoomKey room) {
    final cleared = _ops.any(
      (o) => o.refused == null && ((o.kind == 'clearAll' && room.isBoard) || (o.kind == 'clearThread' && room.isBoard && o.userId == room.withId)),
    );
    final rows = cleared ? const <ChatMessage>[] : (_rooms[room] ?? const <ChatMessage>[]);
    final gone = {
      for (final o in _ops)
        if (o.refused == null && (o.kind == 'delete' || o.kind == 'deleteMany')) ...o.ids,
    };
    var n = 0;
    return [
      for (final m in rows) gone.contains(m.id) && !m.deleted ? m.tombstone() : m,
      for (final o in _ops)
        if (o.kind == 'send' && o.room == room.id)
          ChatMessage(
            id: kPendingIdBase + n++,
            room: room.room,
            authorName: _myName,
            body: o.body,
            createdAt: o.at,
            mine: true,
            fromStaff: isStaff,
            voiceMs: o.voiceMs,
            pendingKey: o.key,
            refused: o.refused,
            localVoice: o.voiceFile == null ? null : (_unsent.pathOf(o.voiceFile!) ?? ''),
          ),
    ];
  }

  /// The newest page of [room].
  Future<void> loadRoom(ChatRoomKey room) async {
    final r = repo;
    if (r == null || _account == null) return;
    final epoch = _epoch;
    try {
      final rows = await r.messages(room);
      if (epoch != _epoch) return;
      _rooms[room] = rows;
      _roomErrors.remove(room);
      _offline = false;
      _saveSoon();
      notifyListeners();
      _prefetch(rows);
    } on ApiException catch (e) {
      if (epoch != _epoch) return;
      if (e.isNetwork) _offline = true;
      if (!_rooms.containsKey(room)) _roomErrors[room] = e.message;
      notifyListeners();
    }
  }

  /// One tick of an open room: what is new after its last message, or, when
  /// [sweep], the last [revisit] messages again (a deletion shows that way;
  /// nothing at all means the room was cleared). True when it changed.
  Future<bool> pollRoom(ChatRoomKey room, {bool sweep = false}) async {
    final r = repo;
    if (r == null || _account == null) return false;
    final current = _rooms[room];
    if (current == null || current.isEmpty) {
      final had = current?.length ?? -1;
      await loadRoom(room);
      return (_rooms[room]?.length ?? -1) != had;
    }
    final epoch = _epoch;
    final from = sweep
        ? (current.length > revisit ? current[current.length - revisit].id : current.first.id)
        : current.last.id + 1;
    try {
      final tail = await r.messages(room, from: from);
      if (epoch != _epoch) return false;
      if (_offline) {
        _offline = false;
        notifyListeners();
      }
      if (tail.isEmpty) {
        if (!sweep) return false;
        await loadRoom(room);
        return !_sameAs(current, _rooms[room] ?? const []);
      }
      final now = _rooms[room] ?? current;
      final merged = [...now.where((m) => m.id < from), ...tail];
      if (_sameAs(now, merged)) return false;
      _rooms[room] = merged;
      _saveSoon();
      notifyListeners();
      _prefetch(tail);
      return true;
    } on ApiException catch (e) {
      if (epoch == _epoch && e.isNetwork && !_offline) {
        _offline = true;
        notifyListeners();
      }
      return false;
    }
  }

  static bool _sameAs(List<ChatMessage> a, List<ChatMessage> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].deleted != b[i].deleted) return false;
    }
    return true;
  }

  // ---- Conversations ----

  /// The administration's inbox, or his own thread, his conversations and
  /// the subscribers he can write to.
  Future<void> loadLists() async {
    final r = repo;
    if (r == null || _account == null) return;
    final epoch = _epoch;
    final at = _unread.newestId;
    try {
      final board = await r.board();
      final direct = isStaff ? const <DirectThread>[] : await r.direct();
      // The administration needs them too: to write to one who never wrote.
      final peers = await r.peers();
      if (epoch != _epoch) return;
      _board = board;
      _direct = direct;
      _peers = peers;
      _listsError = null;
      _listsAt = at;
      _offline = false;
      _saveSoon();
      notifyListeners();
    } on ApiException catch (e) {
      if (epoch != _epoch) return;
      if (e.isNetwork) _offline = true;
      if (_board == null) _listsError = e.message;
      notifyListeners();
    }
  }

  List<BoardThread> _withClears(List<BoardThread> threads) {
    if (_ops.any((o) => o.refused == null && o.kind == 'clearAll')) return const [];
    final cleared = {
      for (final o in _ops)
        if (o.refused == null && o.kind == 'clearThread') o.userId,
    };
    return cleared.isEmpty ? threads : [for (final t in threads) if (!cleared.contains(t.userId)) t];
  }

  // ---- Writes ----

  /// Sends [body] to [room]. Without a connection it waits here and shows at
  /// once. A refusal (too long, too many…) is answered at once and nothing
  /// is kept: the returned words say why.
  Future<String?> send(ChatRoomKey room, String body) => _enqueue(ChatOp(kind: 'send', room: room.id, body: body.trim()));

  /// A recording of [ms] milliseconds; [name]'s extension is its kind.
  Future<String?> sendVoice(ChatRoomKey room, List<int> bytes, String name, int ms) async {
    final file = 'v_${PendingOp.newKey()}';
    if (_unsent.available) {
      await _unsent.save(file, bytes);
    } else {
      _memVoices[file] = bytes;
    }
    return _enqueue(ChatOp(kind: 'send', room: room.id, voiceFile: file, voiceName: name, voiceMs: ms));
  }

  /// Deletes [m]; one that was not sent yet is simply dropped.
  Future<String?> delete(ChatMessage m) async {
    if (m.pending) {
      await discard(m.pendingKey!);
      return null;
    }
    return _enqueue(ChatOp(kind: 'delete', ids: [m.id]));
  }

  /// All or nothing, like the server.
  Future<String?> deleteMany(List<ChatMessage> messages) async {
    for (final m in messages) {
      if (m.pending) await discard(m.pendingKey!);
    }
    final ids = [for (final m in messages) if (!m.pending && !m.deleted) m.id];
    if (ids.isEmpty) return null;
    return _enqueue(ChatOp(kind: ids.length == 1 ? 'delete' : 'deleteMany', ids: ids));
  }

  /// مسح المحادثة: (how many were deleted, or why not).
  Future<(int, String?)> clearThread(int userId) async {
    final seen = (_rooms[ChatRoomKey.board(userId)] ?? const []).length;
    final op = ChatOp(kind: 'clearThread', userId: userId);
    final error = await _enqueue(op);
    return (op.result ?? seen, error);
  }

  /// مسح كل الرسائل الخاصة.
  Future<(int, String?)> clearAll() async {
    final seen = (_board ?? const <BoardThread>[]).fold<int>(0, (a, t) => a + t.messages);
    final op = ChatOp(kind: 'clearAll');
    final error = await _enqueue(op);
    return (op.result ?? seen, error);
  }

  /// Sends a refused message again, as it is.
  Future<String?> retry(String key) async {
    final op = _ops.where((o) => o.key == key).firstOrNull;
    if (op == null) return null;
    op.refused = null;
    await _saveOps();
    notifyListeners();
    await flush();
    return op.refused;
  }

  /// Drops a write that was not sent (and its recording).
  Future<void> discard(String key) async {
    final op = _ops.where((o) => o.key == key).firstOrNull;
    if (op == null) return;
    await _drop(op);
  }

  Future<String?> _enqueue(ChatOp op) async {
    if (repo == null || _account == null) return null;
    _ops.add(op);
    await _saveOps();
    notifyListeners();
    await flush();
    if (op.refused != null) {
      final why = op.refused;
      await _drop(op);
      return why;
    }
    if (_throttledKey == op.key && _ops.contains(op)) {
      final why = _throttled;
      await _drop(op);
      return why;
    }
    return null;
  }

  Future<void> _drop(ChatOp op) async {
    _ops.remove(op);
    if (op.voiceFile != null) {
      _memVoices.remove(op.voiceFile);
      await _quietly(() => _unsent.remove(op.voiceFile!));
    }
    await _saveOps();
    notifyListeners();
  }

  /// Sends what waits, in order. A write the server refuses waits for the
  /// user; a lost connection or a busy server stops the round.
  Future<void> flush() {
    final running = _flushing;
    if (running != null) return running;
    final run = _flushRun().whenComplete(() => _flushing = null);
    return _flushing = run;
  }

  Future<void> _flushRun() async {
    final epoch = _epoch;
    while (true) {
      final op = _ops.where((o) => o.refused == null).firstOrNull;
      if (op == null || repo == null) return;
      try {
        await _sendOp(op);
      } on ApiException catch (e) {
        if (epoch != _epoch) return;
        final gone = e.isNotFound && op.kind != 'send';
        if (!gone) {
          if (e.isNetwork || e.status == 429 || e.status >= 500) {
            if (e.isNetwork) _offline = true;
            _throttledKey = e.status == 429 ? op.key : null;
            _throttled = e.status == 429 ? e.message : null;
            notifyListeners();
            return;
          }
          op.refused = e.message;
          await _saveOps();
          notifyListeners();
          continue;
        }
        // Deleted or cleared by someone else meanwhile: what was asked is done.
        _tombstone(op.ids);
      }
      if (epoch != _epoch) return;
      _offline = false;
      _ops.remove(op);
      await _saveOps();
      _saveSoon();
      notifyListeners();
    }
  }

  Future<void> _sendOp(ChatOp op) async {
    final r = repo!;
    switch (op.kind) {
      case 'send':
        final room = ChatRoomKey.parse(op.room ?? '') ?? const ChatRoomKey.hall();
        ChatVoice? voice;
        if (op.voiceFile != null) {
          final List<int>? bytes = _memVoices[op.voiceFile] ?? await _quietly<List<int>?>(() => _unsent.read(op.voiceFile!));
          if (bytes == null) throw const ApiException(422, 'لم يعد المقطع على هذا الجهاز.');
          voice = ChatVoice(bytes: bytes, name: op.voiceName ?? 'voice.m4a', ms: op.voiceMs ?? 0);
        }
        final sent = await r.send(room, body: op.body, voice: voice, key: op.key);
        if (voice != null) {
          if (_voices.available) await _quietly(() => _voices.save('${sent.id}', voice!.bytes));
          _memVoices.remove(op.voiceFile);
          await _quietly(() => _unsent.remove(op.voiceFile!));
        }
        await _settle(room, sent);
      case 'delete':
        _replace(await r.delete(op.ids.single, key: op.key));
      case 'deleteMany':
        op.result = await r.deleteMany(op.ids, key: op.key);
        _tombstone(op.ids);
      case 'clearThread':
        op.result = await r.clearThread(op.userId!, key: op.key);
        _rooms.remove(ChatRoomKey.board(op.userId));
        _board = _board?.where((t) => t.userId != op.userId).toList();
      case 'clearAll':
        op.result = await r.clearAll(key: op.key);
        _rooms.removeWhere((k, _) => k.isBoard);
        _board = const [];
    }
  }

  /// A sent message joins its room: read from the room's last message on, so
  /// one that arrived just before it is not skipped.
  Future<void> _settle(ChatRoomKey room, ChatMessage sent) async {
    if (!_rooms.containsKey(room)) return;
    await pollRoom(room);
    final rows = _rooms[room];
    if (rows == null || rows.any((m) => m.id == sent.id)) return;
    _rooms[room] = [...rows, sent]..sort((a, b) => a.id.compareTo(b.id));
  }

  void _replace(ChatMessage m) {
    for (final e in _rooms.entries) {
      final i = e.value.indexWhere((x) => x.id == m.id);
      if (i >= 0) e.value[i] = m;
    }
    if (m.deleted) unawaited(_quietly(() => _voices.remove('${m.id}')));
  }

  void _tombstone(List<int> ids) {
    final set = ids.toSet();
    for (final e in _rooms.entries) {
      for (var i = 0; i < e.value.length; i++) {
        final m = e.value[i];
        if (set.contains(m.id) && !m.deleted) e.value[i] = m.tombstone();
      }
    }
    for (final id in ids) {
      unawaited(_quietly(() => _voices.remove('$id')));
    }
  }

  // ---- Recordings ----

  /// Where to play [m] from: a file on this device (downloaded once and kept,
  /// so it plays offline after), or a link (the web keeps no files).
  Future<({String? path, String? url})> voiceOf(ChatMessage m) async {
    final local = m.localVoice;
    if (local != null && local.isNotEmpty) return (path: local, url: null);
    final kept = _voices.pathOf('${m.id}');
    if (kept != null) return (path: kept, url: null);
    final r = repo;
    if (r == null || m.pending) return (path: null, url: null);
    if (_voices.available) {
      final bytes = await r.voice(m.id);
      return (path: await _voices.save('${m.id}', bytes), url: null);
    }
    return (path: null, url: await r.voiceUrl(m.id));
  }

  bool _prefetching = false;

  /// Recordings are kept on the device as they arrive, to play offline.
  void _prefetch(List<ChatMessage> rows) {
    if (!_voices.available || _prefetching) return;
    final want = [
      for (final m in rows.reversed.take(60))
        if (m.hasVoice && !m.deleted && _voices.pathOf('${m.id}') == null) m.id,
    ];
    if (want.isEmpty) return;
    _prefetching = true;
    final epoch = _epoch;
    unawaited(() async {
      try {
        for (final id in want) {
          if (epoch != _epoch || repo == null) return;
          final bytes = await repo!.voice(id);
          if (epoch != _epoch) return;
          await _voices.save('$id', bytes);
        }
      } catch (_) {
        // Tried again with the next page that brings them.
      } finally {
        _prefetching = false;
      }
    }());
  }

  // ---- The device's copies ----

  void _restore(Map<String, dynamic>? saved) {
    if (saved == null) return;
    try {
      final rooms = (saved['rooms'] as Map?)?.cast<String, dynamic>() ?? const {};
      for (final e in rooms.entries) {
        final key = ChatRoomKey.parse(e.key);
        if (key == null) continue;
        _rooms[key] = [for (final m in (e.value as List)) ChatMessage.fromApi((m as Map).cast<String, dynamic>())];
      }
      List<Map<String, dynamic>>? list(String k) =>
          (saved[k] as List?)?.map((e) => (e as Map).cast<String, dynamic>()).toList();
      _board = list('board')?.map(BoardThread.fromApi).toList();
      _direct = list('direct')?.map(DirectThread.fromApi).toList();
      _peers = list('peers')?.map(ChatPeer.fromApi).toList();
      if (saved['unread'] is Map) _unread = ChatUnread.fromApi((saved['unread'] as Map).cast<String, dynamic>());
    } catch (_) {
      // A copy from another version: read again from the server.
      _rooms.clear();
      _board = null;
      _direct = null;
      _peers = null;
    }
  }

  Map<String, dynamic> _snapshot() => {
    'rooms': {
      for (final e in _rooms.entries)
        e.key.id: [
          for (final m in e.value.length > keep ? e.value.sublist(e.value.length - keep) : e.value) m.toApi(),
        ],
    },
    if (_board != null) 'board': [for (final t in _board!) t.toApi()],
    if (_direct != null) 'direct': [for (final t in _direct!) t.toApi()],
    if (_peers != null) 'peers': [for (final p in _peers!) p.toApi()],
    'unread': _unread.toApi(),
  };

  bool _saving = false;
  bool _dirty = false;

  void _saveSoon() {
    if (_account == null) return;
    _dirty = true;
    if (!_saving) unawaited(_saveLoop());
  }

  Future<void> _saveLoop() async {
    _saving = true;
    final epoch = _epoch;
    final file = _roomsFile;
    try {
      while (_dirty && epoch == _epoch) {
        _dirty = false;
        await _quietly(() => file.write(_snapshot()));
      }
    } finally {
      _saving = false;
    }
  }

  Future<void> _saveOps() async {
    if (_account == null) return;
    final file = _outboxFile;
    await _quietly(() => file.write({'ops': [for (final o in _ops) o.toJson()]}));
  }

  static Future<T?> _quietly<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _epoch++;
    chime.dispose();
    super.dispose();
  }
}

/// Ids of messages not sent yet start here (the server's never get there):
/// 2^50, written out. Never `1 << 50`: a browser shifts in 32 bits and makes
/// it 0, so every message looked unsent there and no room was ever marked
/// read on the web link (2026-12-21).
const kPendingIdBase = 1125899906842624;
