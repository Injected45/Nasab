/// المحادثات: what the server sends (`ChatMessageResource`, `Chat` on the
/// backend). Ported from the chat of the العدايل app.
library;

int _int(Object? v) => v is num ? v.toInt() : 0;
int? _intOrNull(Object? v) => v is num ? v.toInt() : null;
String _string(Object? v) => v == null ? '' : '$v';
DateTime? _date(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;

/// Which room: المجلس, a subscriber's thread with the administration, or a
/// conversation between two subscribers. [withId] is the thread's subscriber
/// (board, for the administration) or the other subscriber (direct).
class ChatRoomKey {
  const ChatRoomKey.hall() : room = 'hall', withId = null;
  const ChatRoomKey.board([this.withId]) : room = 'board';
  const ChatRoomKey.direct(int this.withId) : room = 'direct';

  final String room;
  final int? withId;

  bool get isHall => room == 'hall';
  bool get isBoard => room == 'board';
  bool get isDirect => room == 'direct';

  /// For the device's files: «hall», «board:12», «direct:7».
  String get id => withId == null ? room : '$room:$withId';

  static ChatRoomKey? parse(String id) {
    final parts = id.split(':');
    final n = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return switch (parts.first) {
      'hall' => const ChatRoomKey.hall(),
      'board' => ChatRoomKey.board(n),
      'direct' when n != null => ChatRoomKey.direct(n),
      _ => null,
    };
  }

  @override
  bool operator ==(Object other) => other is ChatRoomKey && other.room == room && other.withId == withId;

  @override
  int get hashCode => Object.hash(room, withId);

  @override
  String toString() => id;
}

/// One message. The author's account is not sent: the server says [mine], and
/// a deleted message comes with no words and no recording.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.room,
    required this.authorName,
    required this.body,
    this.createdAt,
    this.mine = false,
    this.fromStaff = false,
    this.deleted = false,
    this.threadUserId,
    this.threadName = '',
    this.peerId,
    this.authorId,
    this.hasVoice = false,
    this.voiceMs,
    this.hasImage = false,
    this.imageW,
    this.imageH,
    this.imageUrl,
    this.thumbUrl,
    this.pendingKey,
    this.refused,
    this.localVoice,
    this.localImage,
  });

  /// Rising with every message: the order and the polling cursor.
  final int id;

  /// 'hall' | 'board' | 'direct', as the server says it.
  final String room;
  final String authorName;
  final String body;
  final DateTime? createdAt;
  final bool mine;
  final bool fromStaff;
  final bool deleted;
  final int? threadUserId;
  final String threadName;
  final int? peerId;

  /// Sent to a super admin only, for a subscriber's message: opens his thread.
  final int? authorId;
  final bool hasVoice;
  final int? voiceMs;

  /// A picture (owner, 2026-12-25), with its size as it is seen, so that its
  /// place is held before it has come.
  final bool hasImage;
  final int? imageW;
  final int? imageH;

  /// Signed links to its reading copy and its thumbnail (the web keeps no files).
  final String? imageUrl;
  final String? thumbUrl;

  /// Set while the message waits on this device to be sent.
  final String? pendingKey;

  /// Why the server refused it (it waits for the user to try again or drop it).
  final String? refused;

  /// The recording on this device, for a message not sent yet.
  final String? localVoice;

  /// The picture of a message not sent yet: its file on this device, or ''
  /// where there are no files (the web keeps it in memory: [ChatStore.unsentImage]).
  final String? localImage;

  bool get pending => pendingKey != null;
  bool get isVoice => hasVoice || localVoice != null;
  bool get isImage => hasImage || localImage != null;

  /// Width over height, kept between a tall page and a wide view.
  double get imageRatio {
    final w = imageW, h = imageH;
    if (w == null || h == null || w <= 0 || h <= 0) return 1;
    return (w / h).clamp(0.5, 2.0);
  }

  factory ChatMessage.fromApi(Map<String, dynamic> j) => ChatMessage(
    id: _int(j['id']),
    room: j['room'] is String ? j['room'] as String : 'hall',
    authorName: _string(j['author_name']),
    body: _string(j['body']),
    createdAt: _date(j['created_at']),
    mine: j['mine'] == true,
    fromStaff: j['from_staff'] == true,
    deleted: j['deleted'] == true,
    threadUserId: _intOrNull(j['thread_user_id']),
    threadName: _string(j['thread_name']),
    peerId: _intOrNull(j['peer_id']),
    authorId: _intOrNull(j['author_id']),
    hasVoice: j['has_voice'] == true,
    voiceMs: _intOrNull(j['voice_ms']),
    hasImage: j['has_image'] == true,
    imageW: _intOrNull(j['image_w']),
    imageH: _intOrNull(j['image_h']),
    imageUrl: j['image_url'] as String?,
    thumbUrl: j['image_thumb_url'] as String?,
  );

  Map<String, dynamic> toApi() => {
    'id': id,
    'room': room,
    'author_name': authorName,
    'body': body,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'mine': mine,
    'from_staff': fromStaff,
    'deleted': deleted,
    'thread_user_id': threadUserId,
    'thread_name': threadName,
    'peer_id': peerId,
    'author_id': authorId,
    'has_voice': hasVoice,
    'voice_ms': voiceMs,
    'has_image': hasImage,
    'image_w': imageW,
    'image_h': imageH,
    'image_url': imageUrl,
    'image_thumb_url': thumbUrl,
  };

  /// What is left once deleted: its place, without words or recording.
  ChatMessage tombstone() => ChatMessage(
    id: id,
    room: room,
    authorName: authorName,
    body: '',
    createdAt: createdAt,
    mine: mine,
    fromStaff: fromStaff,
    deleted: true,
    threadUserId: threadUserId,
    threadName: threadName,
    peerId: peerId,
    authorId: authorId,
  );
}

/// The last message of a conversation, for a row of a list.
mixin _LastMessage {
  int get messages;
  String get lastBody;
  bool get lastVoice;
  bool get lastDeleted;
  int get lastId;
  DateTime? get lastAt;
  bool get lastImage;
}

/// One subscriber's thread with the administration, as its inbox lists it.
class BoardThread with _LastMessage {
  const BoardThread({
    required this.userId,
    required this.name,
    required this.messages,
    required this.lastBody,
    required this.lastId,
    this.lastVoice = false,
    this.lastImage = false,
    this.lastDeleted = false,
    this.lastAt,
    this.lastFromStaff = false,
  });

  final int userId;
  final String name;
  @override
  final int messages;
  @override
  final String lastBody;
  @override
  final bool lastVoice;
  @override
  final bool lastImage;
  @override
  final bool lastDeleted;
  @override
  final int lastId;
  @override
  final DateTime? lastAt;

  /// The administration spoke last: nobody waits for an answer.
  final bool lastFromStaff;

  factory BoardThread.fromApi(Map<String, dynamic> j) => BoardThread(
    userId: _int(j['user_id']),
    name: _string(j['name']),
    messages: _int(j['messages']),
    lastBody: _string(j['last_body']),
    lastVoice: j['last_voice'] == true,
    lastImage: j['last_image'] == true,
    lastDeleted: j['last_deleted'] == true,
    lastId: _int(j['last_id']),
    lastAt: _date(j['last_at']),
    lastFromStaff: j['last_from_staff'] == true,
  );

  Map<String, dynamic> toApi() => {
    'user_id': userId,
    'name': name,
    'messages': messages,
    'last_body': lastBody,
    'last_voice': lastVoice,
    'last_image': lastImage,
    'last_deleted': lastDeleted,
    'last_id': lastId,
    'last_at': lastAt?.toUtc().toIso8601String(),
    'last_from_staff': lastFromStaff,
  };
}

/// A conversation between him and another subscriber.
class DirectThread with _LastMessage {
  const DirectThread({
    required this.userId,
    required this.name,
    required this.messages,
    required this.lastBody,
    required this.lastId,
    this.lastVoice = false,
    this.lastImage = false,
    this.lastDeleted = false,
    this.lastAt,
    this.lastMine = false,
  });

  /// The other subscriber, never the reader.
  final int userId;
  final String name;
  @override
  final int messages;
  @override
  final String lastBody;
  @override
  final bool lastVoice;
  @override
  final bool lastImage;
  @override
  final bool lastDeleted;
  @override
  final int lastId;
  @override
  final DateTime? lastAt;
  final bool lastMine;

  factory DirectThread.fromApi(Map<String, dynamic> j) => DirectThread(
    userId: _int(j['user_id']),
    name: _string(j['name']),
    messages: _int(j['messages']),
    lastBody: _string(j['last_body']),
    lastVoice: j['last_voice'] == true,
    lastImage: j['last_image'] == true,
    lastDeleted: j['last_deleted'] == true,
    lastId: _int(j['last_id']),
    lastAt: _date(j['last_at']),
    lastMine: j['last_mine'] == true,
  );

  Map<String, dynamic> toApi() => {
    'user_id': userId,
    'name': name,
    'messages': messages,
    'last_body': lastBody,
    'last_voice': lastVoice,
    'last_image': lastImage,
    'last_deleted': lastDeleted,
    'last_id': lastId,
    'last_at': lastAt?.toUtc().toIso8601String(),
    'last_mine': lastMine,
  };
}

/// A subscriber he can write to.
class ChatPeer {
  const ChatPeer({required this.id, required this.name});
  final int id;
  final String name;

  factory ChatPeer.fromApi(Map<String, dynamic> j) => ChatPeer(id: _int(j['id']), name: _string(j['name']));

  Map<String, dynamic> toApi() => {'id': id, 'name': name};
}

/// The read marks this device keeps: the newest message read in all, in
/// المجلس, in each board thread and in each direct conversation. They only rise.
class ChatMarks {
  ChatMarks({this.read = 0, this.hall = 0, Map<int, int>? board, Map<int, int>? direct})
    : board = board ?? {},
      direct = direct ?? {};

  /// Seen up to: raised when المحادثات is open on the screen and when any room
  /// is read. The tab counts from it ([ChatUnread.count]).
  int read;
  int hall;
  final Map<int, int> board;
  final Map<int, int> direct;

  static Map<int, int> _map(Object? v) => {
    if (v is Map)
      for (final e in v.entries)
        if (int.tryParse('${e.key}') != null && e.value is num) int.parse('${e.key}'): (e.value as num).toInt(),
  };

  factory ChatMarks.fromJson(Map<String, dynamic>? j) => ChatMarks(
    read: _int(j?['read']),
    hall: _int(j?['hall']),
    board: _map(j?['board']),
    direct: _map(j?['direct']),
  );

  Map<String, dynamic> toJson() => {
    'read': read,
    'hall': hall,
    'board': {for (final e in board.entries) '${e.key}': e.value},
    'direct': {for (final e in direct.entries) '${e.key}': e.value},
  };

  /// Raises the marks of [room] to [id]; true when one moved.
  bool mark(ChatRoomKey room, int id) {
    var moved = false;
    if (id > read) {
      read = id;
      moved = true;
    }
    int up(int was) {
      if (id > was) moved = true;
      return id > was ? id : was;
    }

    switch (room.room) {
      case 'hall':
        hall = up(hall);
      case 'board':
        if (room.withId != null) board[room.withId!] = up(board[room.withId!] ?? 0);
      case 'direct':
        direct[room.withId!] = up(direct[room.withId!] ?? 0);
    }
    return moved;
  }
}

/// What waits for him, as `GET chat/unread` counts it against [ChatMarks].
class ChatUnread {
  const ChatUnread({
    this.count = 0,
    this.newest,
    this.newestId = 0,
    this.hall = 0,
    this.board = const {},
    this.direct = const {},
  });

  /// What came, in all rooms, after [ChatMarks.read]: since المحادثات was last
  /// open. The tab's circle shows it, at most 100 («99+» above 99); the rooms
  /// inside keep their own counts until each is read.
  final int count;

  /// The newest message waiting, for the notification.
  final ChatMessage? newest;
  final int newestId;
  final int hall;
  final Map<int, int> board;
  final Map<int, int> direct;

  int get private => [...board.values, ...direct.values].fold(0, (a, b) => a + b);

  factory ChatUnread.fromApi(Map<String, dynamic> j) => ChatUnread(
    count: _int(j['count']),
    newest: j['newest'] is Map ? ChatMessage.fromApi((j['newest'] as Map).cast<String, dynamic>()) : null,
    newestId: _int(j['newest_id']),
    hall: _int(j['hall']),
    board: ChatMarks._map(j['board']),
    direct: ChatMarks._map(j['direct']),
  );

  Map<String, dynamic> toApi() => {
    'count': count,
    'newest': newest?.toApi(),
    'newest_id': newestId,
    'hall': hall,
    'board': {for (final e in board.entries) '${e.key}': e.value},
    'direct': {for (final e in direct.entries) '${e.key}': e.value},
  };
}
