import 'dart:async';
import 'dart:typed_data';

import 'package:nasab_app/chat/chat_models.dart';
import 'package:nasab_app/chat/chat_repository.dart';
import 'package:nasab_app/core/api_exception.dart';

class _Row {
  _Row({
    required this.id,
    required this.author,
    required this.authorName,
    required this.fromStaff,
    required this.body,
    this.thread,
    this.a,
    this.b,
    this.voice,
    this.voiceMs,
    this.image,
  });
  final int id;
  final int author;
  final String authorName;
  final bool fromStaff;
  String body;
  final int? thread;
  final int? a;
  final int? b;
  List<int>? voice;
  int? voiceMs;
  List<int>? image;
  bool deleted = false;

  String get room => a != null ? 'direct' : (thread != null ? 'board' : 'hall');
}

/// The chat server in memory, with its rules (`App\Services\Chat`): who reads
/// which room, who writes and deletes what, the counts of what waits, and one
/// answer per `Idempotency-Key`. [me] is the account asking.
class FakeChatRepository implements ChatRepository {
  FakeChatRepository({this.me = 1, Map<int, String>? users, Set<int>? staff})
    : users = users ?? {1: 'مدير', 2: 'علي', 3: 'عمر', 4: 'زيد'},
      staff = staff ?? {1};

  int me;
  final Map<int, String> users;
  final Set<int> staff;
  final List<_Row> _rows = [];
  int _next = 1;

  /// No connection: every call fails as unreachable.
  bool offline = false;

  /// The next write is done but its answer is lost.
  bool loseNextAnswer = false;

  /// The next write is refused (422) with these words.
  String? refuseNext;

  /// Every write that reached the server, by key: a key is applied once.
  final Map<String, Object> _answers = {};
  int writes = 0;
  int reads = 0;

  /// Reads of a whole room (not from a cursor): a room opened, or read again.
  int roomReads = 0;

  /// Raised to sign the picture links anew (they last half an hour).
  int linkVersion = 0;

  bool get _staff => staff.contains(me);

  bool _sees(_Row r) =>
      (r.thread == null && r.a == null) ||
      (r.thread != null && (_staff || r.thread == me)) ||
      r.a == me ||
      r.b == me;

  ChatMessage _message(_Row r) => ChatMessage(
    id: r.id,
    room: r.room,
    authorName: r.authorName,
    body: r.deleted ? '' : r.body,
    createdAt: DateTime(2026, 12, 21, 10, r.id % 60),
    mine: r.author == me,
    fromStaff: r.fromStaff,
    deleted: r.deleted,
    threadUserId: r.thread,
    threadName: r.thread == null ? '' : users[r.thread] ?? '',
    peerId: r.a == null ? null : (r.a == me ? r.b : r.a),
    authorId: _staff && !r.fromStaff ? r.author : null,
    hasVoice: !r.deleted && r.voice != null,
    voiceMs: r.deleted ? null : r.voiceMs,
    hasImage: !r.deleted && r.image != null,
    imageW: r.deleted || r.image == null ? null : 400,
    imageH: r.deleted || r.image == null ? null : 300,
    imageUrl: r.deleted || r.image == null ? null : 'https://api.test/chat-image/${r.id}?v=$linkVersion&signature=x',
    thumbUrl: r.deleted || r.image == null ? null : 'https://api.test/chat-image/${r.id}?v=$linkVersion&size=thumb&signature=x',
  );

  void _online() {
    if (offline) throw const ApiException(0, ApiException.connection);
  }

  T _once<T extends Object>(String key, T Function() write) {
    _online();
    final saved = _answers[key];
    if (saved != null) return saved as T;
    final refuse = refuseNext;
    if (refuse != null) {
      refuseNext = null;
      throw ApiException(422, refuse);
    }
    final answer = write();
    writes++;
    _answers[key] = answer;
    if (loseNextAnswer) {
      loseNextAnswer = false;
      throw const ApiException(0, ApiException.connection);
    }
    return answer;
  }

  bool _inRoom(_Row r, ChatRoomKey room) => switch (room.room) {
    'board' => r.thread == (room.withId ?? me),
    'direct' => r.a != null && {r.a, r.b}.containsAll({me, room.withId}),
    _ => r.thread == null && r.a == null,
  };

  /// A message written straight on the server, by [author].
  ChatMessage post(int author, ChatRoomKey room, String body, {List<int>? voice, int? voiceMs, List<int>? image}) {
    final asStaff = staff.contains(author);
    final row = _Row(
      id: _next++,
      author: author,
      authorName: users[author] ?? '',
      fromStaff: asStaff,
      body: body,
      thread: room.isBoard ? (asStaff ? room.withId : author) : null,
      a: room.isDirect ? (author < room.withId! ? author : room.withId) : null,
      b: room.isDirect ? (author < room.withId! ? room.withId : author) : null,
      voice: voice,
      voiceMs: voiceMs,
      image: image,
    );
    _rows.add(row);
    return _message(row);
  }

  /// Deleted on the server by someone else.
  void remove(int id) {
    final r = _rows.firstWhere((r) => r.id == id);
    r
      ..deleted = true
      ..body = ''
      ..voice = null
      ..image = null;
  }

  /// Cleared on the server by someone else.
  void wipeBoard(int user) => _rows.removeWhere((r) => r.thread == user);

  int get count => _rows.length;

  @override
  Future<List<ChatMessage>> messages(ChatRoomKey room, {int? from}) async {
    _online();
    reads++;
    if (from == null) roomReads++;
    if (room.isDirect && _staff) throw const ApiException(403, 'المحادثة الثنائية بين المشتركين وحدهم.');
    final rows = [for (final r in _rows) if (_sees(r) && _inRoom(r, room)) r];
    final page = from == null
        ? rows.sublist(rows.length > 200 ? rows.length - 200 : 0)
        : [for (final r in rows) if (r.id >= from) r];
    return [for (final r in page) _message(r)];
  }

  @override
  Future<ChatMessage> send(
    ChatRoomKey room, {
    required String body,
    ChatVoice? voice,
    ChatImage? image,
    required String key,
  }) async => _once(key, () {
    if (room.isDirect && _staff) throw const ApiException(403, 'المحادثة الثنائية بين المشتركين وحدهم.');
    if (room.isDirect && room.withId == me) throw const ApiException(422, 'لا يمكنك مراسلة نفسك.');
    if (body.trim().isEmpty && voice == null && image == null) throw const ApiException(422, 'الرسالة فارغة.');
    if (voice != null && image != null) throw const ApiException(422, 'أرسل الصورة وحدها أو المقطع وحده.');
    if (body.trim().length > 1000) throw const ApiException(422, 'الرسالة أطول من 1000 حرف.');
    if (image != null) sentImages.add(image);
    return post(me, room, body.trim(), voice: voice?.bytes, voiceMs: voice?.ms, image: image?.bytes);
  });

  /// Every picture that reached the server, in order.
  final List<ChatImage> sentImages = [];

  /// Every picture asked for: the message's id, and whether its thumbnail.
  final List<(int, bool)> imageReads = [];

  void _deletable(_Row r) {
    if (r.author != me && !(_staff && r.room != 'direct')) throw const ApiException(403, 'لا يمكنك حذف رسالة غيرك.');
  }

  _Row _find(int id) {
    final r = _rows.where((r) => r.id == id && _sees(r)).firstOrNull;
    if (r == null) throw const ApiException(404, 'العنصر غير موجود.');
    return r;
  }

  @override
  Future<ChatMessage> delete(int id, {required String key}) async => _once(key, () {
    final r = _find(id);
    _deletable(r);
    remove(id);
    return _message(r);
  });

  @override
  Future<int> deleteMany(List<int> ids, {required String key}) async => _once(key, () {
    final rows = [for (final id in ids) _find(id)];
    rows.forEach(_deletable);
    var n = 0;
    for (final r in rows) {
      if (!r.deleted) {
        remove(r.id);
        n++;
      }
    }
    return n;
  });

  @override
  Future<int> clearThread(int userId, {required String key}) async => _once(key, () {
    if (!_staff) throw const ApiException(403, 'مسح المحادثات متاح للإدارة العليا فقط.');
    final n = _rows.where((r) => r.thread == userId).length;
    wipeBoard(userId);
    return n;
  });

  @override
  Future<int> clearAll({required String key}) async => _once(key, () {
    if (!_staff) throw const ApiException(403, 'مسح المحادثات متاح للإدارة العليا فقط.');
    final n = _rows.where((r) => r.thread != null).length;
    _rows.removeWhere((r) => r.thread != null);
    return n;
  });

  ({int messages, _Row last}) _summary(Iterable<_Row> rows) => (messages: rows.length, last: rows.last);

  @override
  Future<List<BoardThread>> board() async {
    _online();
    final threads = <int, List<_Row>>{};
    for (final r in _rows) {
      if (r.thread != null && (_staff || r.thread == me)) threads.putIfAbsent(r.thread!, () => []).add(r);
    }
    final out = [
      for (final e in threads.entries)
        (e.key, _summary(e.value)),
    ]..sort((x, y) => y.$2.last.id.compareTo(x.$2.last.id));
    return [
      for (final (user, s) in out)
        BoardThread(
          userId: user,
          name: users[user] ?? '',
          messages: s.messages,
          lastBody: s.last.deleted ? '' : s.last.body,
          lastDeleted: s.last.deleted,
          lastVoice: !s.last.deleted && s.last.voice != null,
          lastImage: !s.last.deleted && s.last.image != null,
          lastId: s.last.id,
          lastFromStaff: s.last.fromStaff,
        ),
    ];
  }

  @override
  Future<List<DirectThread>> direct() async {
    _online();
    if (_staff) return const [];
    final pairs = <int, List<_Row>>{};
    for (final r in _rows) {
      if (r.a == me || r.b == me) pairs.putIfAbsent(r.a == me ? r.b! : r.a!, () => []).add(r);
    }
    final out = [for (final e in pairs.entries) (e.key, _summary(e.value))]
      ..sort((x, y) => y.$2.last.id.compareTo(x.$2.last.id));
    return [
      for (final (other, s) in out)
        DirectThread(
          userId: other,
          name: users[other] ?? '',
          messages: s.messages,
          lastBody: s.last.deleted ? '' : s.last.body,
          lastDeleted: s.last.deleted,
          lastImage: !s.last.deleted && s.last.image != null,
          lastId: s.last.id,
          lastMine: s.last.author == me,
        ),
    ];
  }

  @override
  Future<List<ChatPeer>> peers() async {
    _online();
    return [
      for (final e in users.entries)
        if (e.key != me && !staff.contains(e.key)) ChatPeer(id: e.key, name: e.value),
    ];
  }

  @override
  Future<ChatUnread> unread(ChatMarks marks) async {
    _online();
    reads++;
    // Counted now, against the marks as sent; [holdUnread] keeps the answer on
    // its way, while the device's marks may rise.
    final answer = _count(ChatMarks.fromJson(marks.toJson()));
    final hold = holdUnread;
    if (hold != null) await hold.future;
    return answer;
  }

  /// While set, a count waits for it: an answer still on its way.
  Completer<void>? holdUnread;

  ChatUnread _count(ChatMarks marks) {
    final waiting = [for (final r in _rows) if (_sees(r) && !r.deleted && r.author != me) r];
    final board = <int, int>{};
    final direct = <int, int>{};
    for (final r in waiting) {
      if (r.thread != null && r.id > (marks.board[r.thread] ?? 0)) board[r.thread!] = (board[r.thread!] ?? 0) + 1;
      if (r.a != null) {
        final other = r.a == me ? r.b! : r.a!;
        if (r.id > (marks.direct[other] ?? 0)) direct[other] = (direct[other] ?? 0) + 1;
      }
    }
    final after = [for (final r in waiting) if (r.id > marks.read) r];
    final seen = [for (final r in _rows) if (_sees(r)) r.id];
    return ChatUnread(
      count: after.length > 100 ? 100 : after.length,
      newest: after.isEmpty ? null : _message(after.last),
      newestId: seen.isEmpty ? 0 : seen.reduce((a, b) => a > b ? a : b),
      hall: [for (final r in waiting) if (r.room == 'hall' && r.id > marks.hall) r].length,
      board: board,
      direct: direct,
    );
  }

  @override
  Future<Uint8List> voice(int id) async {
    _online();
    final r = _find(id);
    if (r.voice == null) throw const ApiException(404, 'العنصر غير موجود.');
    return Uint8List.fromList(r.voice!);
  }

  @override
  Future<String> voiceUrl(int id) async {
    _online();
    return 'https://api.test/chat-voice/$id?signature=x';
  }

  /// The picture's own bytes, then a marker byte for which copy it is.
  @override
  Future<Uint8List> image(int id, {bool thumb = false}) async {
    _online();
    final r = _find(id);
    if (r.image == null) throw const ApiException(404, 'العنصر غير موجود.');
    imageReads.add((id, thumb));
    return Uint8List.fromList([...r.image!, thumb ? 1 : 2]);
  }
}
