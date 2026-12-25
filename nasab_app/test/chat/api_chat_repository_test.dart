import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:nasab_app/chat/chat_models.dart';
import 'package:nasab_app/chat/chat_repository.dart';
import 'package:nasab_app/core/api_client.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';

/// Shapes copied from `ChatMessageResource` and `ChatController`.
const row = {
  'id': 12,
  'room': 'direct',
  'author_name': 'علي',
  'from_staff': false,
  'mine': false,
  'body': 'مرحبا',
  'deleted': false,
  'created_at': '2026-12-21T10:30:00+00:00',
  'thread_user_id': null,
  'thread_name': '',
  'peer_id': 3,
  'author_id': null,
  'has_voice': true,
  'voice_ms': 4200,
};

void main() {
  late DioAdapter server;
  late ApiChatRepository repo;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    server = DioAdapter(dio: dio);
    repo = ApiChatRepository(ApiClient(dio: dio, tokens: MemoryTokenStore()));
  });

  test('reads a room from a cursor and parses a message', () async {
    server.onGet(
      '/chat/messages',
      (s) => s.reply(200, {'data': [row]}),
      queryParameters: {'room': 'direct', 'with': 3, 'from': 12},
    );
    final m = (await repo.messages(const ChatRoomKey.direct(3), from: 12)).single;
    expect(m.id, 12);
    expect(m.room, 'direct');
    expect(m.peerId, 3);
    expect(m.hasVoice, isTrue);
    expect(m.voiceMs, 4200);
    expect(m.createdAt!.isUtc, isFalse);
    expect(ChatMessage.fromApi(m.toApi()).toApi(), m.toApi());
  });

  test('sends a message with its key, and says why when it is refused', () async {
    server.onPost(
      '/chat/messages',
      (s) => s.reply(201, {'data': {...row, 'mine': true}}),
      data: {'room': 'hall', 'body': 'السلام عليكم'},
      headers: {'Idempotency-Key': 'k-1'},
    );
    expect((await repo.send(const ChatRoomKey.hall(), body: 'السلام عليكم', key: 'k-1')).mine, isTrue);

    server.onPost(
      '/chat/messages',
      (s) => s.reply(429, {'message': 'أرسلت رسائل كثيرة في وقت قصير، انتظر قليلاً.'}),
      data: {'room': 'hall', 'body': 'x'},
    );
    await expectLater(
      repo.send(const ChatRoomKey.hall(), body: 'x', key: 'k-2'),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 429)),
    );
  });

  test('asks what waits with the marks as id:mark pairs', () async {
    server.onGet(
      '/chat/unread',
      (s) => s.reply(200, {
        'count': 3,
        'newest': row,
        'newest_id': 15,
        'hall': 1,
        'board': {'2': 1},
        'direct': {'3': 1},
      }),
      queryParameters: {'read': 10, 'hall': 9, 'board': '2:8', 'direct': '3:7,4:2'},
    );
    final u = await repo.unread(ChatMarks(read: 10, hall: 9, board: {2: 8}, direct: {3: 7, 4: 2}));
    expect(u.count, 3);
    expect(u.newest!.body, 'مرحبا');
    expect(u.board, {2: 1});
    expect(u.direct, {3: 1});
    expect(u.private, 2);
  });

  test('deletes, clears and lists', () async {
    server
      ..onDelete('/chat/messages/12', (s) => s.reply(200, {'data': {...row, 'deleted': true, 'body': ''}}))
      ..onPost('/chat/messages/delete', (s) => s.reply(200, {'deleted': 2}), data: {'ids': [1, 2]})
      ..onDelete('/chat/board/2', (s) => s.reply(200, {'deleted': 5}))
      ..onDelete('/chat/board', (s) => s.reply(200, {'deleted': 9}))
      ..onGet('/chat/board', (s) => s.reply(200, {
            'data': [
              {'user_id': 2, 'name': 'علي', 'messages': 4, 'last_body': 'تفضل', 'last_voice': false, 'last_deleted': false, 'last_id': 30, 'last_at': '2026-12-21T10:30:00+00:00', 'last_from_staff': true},
            ],
          }))
      ..onGet('/chat/peers', (s) => s.reply(200, {
            'data': [
              {'id': 3, 'name': 'عمر'},
            ],
          }));
    expect((await repo.delete(12, key: 'a')).deleted, isTrue);
    expect(await repo.deleteMany([1, 2], key: 'b'), 2);
    expect(await repo.clearThread(2, key: 'c'), 5);
    expect(await repo.clearAll(key: 'd'), 9);
    expect((await repo.board()).single.lastFromStaff, isTrue);
    expect((await repo.peers()).single.name, 'عمر');
  });

  test('a picture goes up in a form with its words and key, and comes down as the thumbnail or the reading copy', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    final sent = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      sent.add(o);
      h.next(o);
    }));
    final server = DioAdapter(dio: dio);
    final repo = ApiChatRepository(ApiClient(dio: dio, tokens: MemoryTokenStore()));
    final picture = {
      ...row,
      'room': 'hall',
      'peer_id': null,
      'body': 'شجرة جدي',
      'has_voice': false,
      'voice_ms': null,
      'has_image': true,
      'image_w': 1086,
      'image_h': 1448,
      'image_url': 'https://api.test/api/v1/chat-image/12?expires=1&signature=x',
      'image_thumb_url': 'https://api.test/api/v1/chat-image/12?expires=1&size=thumb&signature=x',
    };
    server.onPost('/chat/messages', (s) => s.reply(201, {'data': picture}), data: Matchers.any);
    final m = await repo.send(
      const ChatRoomKey.hall(),
      body: 'شجرة جدي',
      image: const ChatImage(bytes: [1, 2, 3], name: 'tree.png'),
      key: 'k-9',
    );
    final form = sent.last.data as FormData;
    expect([for (final f in form.fields) '${f.key}=${f.value}'], ['room=hall', 'body=شجرة جدي']);
    expect(form.files.single.key, 'image');
    expect(form.files.single.value.filename, 'tree.png');
    expect(sent.last.headers['Idempotency-Key'], 'k-9');
    expect((m.isImage, m.imageW, m.imageH), (true, 1086, 1448));
    expect(m.imageRatio, closeTo(1086 / 1448, 0.001));
    expect(m.thumbUrl, contains('size=thumb'));
    expect(ChatMessage.fromApi(m.toApi()).toApi(), m.toApi());

    server.onGet('/chat/messages/12/image', (s) => s.reply(200, 'v'));
    expect(await repo.image(12), isNotEmpty);
    expect(sent.last.queryParameters, isEmpty, reason: 'the reading copy');
    server.onGet('/chat/messages/12/image', (s) => s.reply(200, 't'), queryParameters: {'size': 'thumb'});
    expect(await repo.image(12, thumb: true), isNotEmpty);
    expect(sent.last.queryParameters, {'size': 'thumb'});
  });
}
