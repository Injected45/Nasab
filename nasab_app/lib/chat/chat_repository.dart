import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../core/api_client.dart';
import 'chat_models.dart';

/// A recording to send with a message.
class ChatVoice {
  const ChatVoice({required this.bytes, required this.name, required this.ms});
  final List<int> bytes;

  /// The file name; its extension tells the server the kind (m4a, webm…).
  final String name;
  final int ms;
}

/// A picture to send with a message (owner, 2026-12-25).
class ChatImage {
  const ChatImage({required this.bytes, required this.name});
  final List<int> bytes;

  /// The file name; its extension tells the server the kind (jpg, png, webp).
  final String name;
}

/// Every chat call the app makes (`ChatController` on the backend).
/// Writes take the `Idempotency-Key` of the write, repeated on every retry.
abstract class ChatRepository {
  /// The newest page of a room, or everything from [from] on.
  Future<List<ChatMessage>> messages(ChatRoomKey room, {int? from});
  Future<ChatMessage> send(ChatRoomKey room, {required String body, ChatVoice? voice, ChatImage? image, required String key});
  Future<ChatMessage> delete(int id, {required String key});
  Future<int> deleteMany(List<int> ids, {required String key});
  Future<int> clearThread(int userId, {required String key});
  Future<int> clearAll({required String key});
  Future<List<BoardThread>> board();
  Future<List<DirectThread>> direct();
  Future<List<ChatPeer>> peers();
  Future<ChatUnread> unread(ChatMarks marks);
  Future<Uint8List> voice(int id);

  /// A link that plays the recording for 30 minutes (the web version).
  Future<String> voiceUrl(int id);

  /// The picture of a message: its thumbnail, or the reading copy.
  Future<Uint8List> image(int id, {bool thumb = false});
}

class ApiChatRepository implements ChatRepository {
  ApiChatRepository(this._api);
  final ApiClient _api;

  static Map<String, dynamic> _roomQuery(ChatRoomKey room) => {
    'room': room.room,
    if (room.withId != null) 'with': room.withId,
  };

  static List<Map<String, dynamic>> _rows(dynamic data) => [
    for (final r in ((data as Map)['data'] as List)) (r as Map).cast<String, dynamic>(),
  ];

  static int _deleted(dynamic data) => ((data as Map)['deleted'] as num?)?.toInt() ?? 0;

  @override
  Future<List<ChatMessage>> messages(ChatRoomKey room, {int? from}) async {
    final r = await _api.get('/chat/messages', query: {..._roomQuery(room), 'from': ?from});
    return [for (final j in _rows(r.data)) ChatMessage.fromApi(j)];
  }

  @override
  Future<ChatMessage> send(
    ChatRoomKey room, {
    required String body,
    ChatVoice? voice,
    ChatImage? image,
    required String key,
  }) async {
    final fields = {..._roomQuery(room), 'body': body};
    final ApiResponse r;
    if (voice == null && image == null) {
      r = await _api.post('/chat/messages', data: fields, key: key);
    } else {
      r = await _api.upload(
        '/chat/messages',
        FormData.fromMap({
          ...fields,
          if (voice != null) ...{
            'voice_ms': voice.ms,
            'voice': MultipartFile.fromBytes(voice.bytes, filename: voice.name),
          },
          if (image != null) 'image': MultipartFile.fromBytes(image.bytes, filename: image.name),
        }),
        key: key,
      );
    }
    return ChatMessage.fromApi(((r.data as Map)['data'] as Map).cast<String, dynamic>());
  }

  @override
  Future<ChatMessage> delete(int id, {required String key}) async {
    final r = await _api.delete('/chat/messages/$id', key: key);
    return ChatMessage.fromApi(((r.data as Map)['data'] as Map).cast<String, dynamic>());
  }

  @override
  Future<int> deleteMany(List<int> ids, {required String key}) async =>
      _deleted((await _api.post('/chat/messages/delete', data: {'ids': ids}, key: key)).data);

  @override
  Future<int> clearThread(int userId, {required String key}) async =>
      _deleted((await _api.delete('/chat/board/$userId', key: key)).data);

  @override
  Future<int> clearAll({required String key}) async => _deleted((await _api.delete('/chat/board', key: key)).data);

  @override
  Future<List<BoardThread>> board() async => [
    for (final j in _rows((await _api.get('/chat/board')).data)) BoardThread.fromApi(j),
  ];

  @override
  Future<List<DirectThread>> direct() async => [
    for (final j in _rows((await _api.get('/chat/direct')).data)) DirectThread.fromApi(j),
  ];

  @override
  Future<List<ChatPeer>> peers() async => [
    for (final j in _rows((await _api.get('/chat/peers')).data)) ChatPeer.fromApi(j),
  ];

  @override
  Future<ChatUnread> unread(ChatMarks marks) async {
    String pairs(Map<int, int> m) => [for (final e in m.entries) '${e.key}:${e.value}'].join(',');
    final r = await _api.get(
      '/chat/unread',
      query: {
        'read': marks.read,
        'hall': marks.hall,
        if (marks.board.isNotEmpty) 'board': pairs(marks.board),
        if (marks.direct.isNotEmpty) 'direct': pairs(marks.direct),
      },
    );
    return ChatUnread.fromApi(r.json);
  }

  @override
  Future<Uint8List> voice(int id) => _api.download('/chat/messages/$id/voice');

  @override
  Future<String> voiceUrl(int id) async => (await _api.get('/chat/messages/$id/voice-url')).json['url'] as String;

  @override
  Future<Uint8List> image(int id, {bool thumb = false}) =>
      _api.download('/chat/messages/$id/image', query: thumb ? const {'size': 'thumb'} : null);
}
