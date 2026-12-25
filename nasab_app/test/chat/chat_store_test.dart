import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/chat_chime.dart';
import 'package:nasab_app/chat/chat_models.dart';
import 'package:nasab_app/chat/chat_store.dart';
import 'package:nasab_app/data/media_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/me.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_chat_repository.dart';

class _CountingChime extends ChatChime {
  int rang = 0;
  @override
  Future<void> play() async => rang++;
}

Me _me(int id, String role, String name) => Me.fromJson({...meFor(role), 'id': id, 'name': name});

const hall = ChatRoomKey.hall();

void main() {
  late FakeChatRepository server;
  late MemorySnapshotCache cache;
  late MemorySnapshotCache vault;
  late MemoryMediaStore media;
  late _CountingChime chime;

  ChatStore open() => ChatStore(repo: server, cache: cache, vault: vault, media: media, chime: chime);

  setUp(() {
    server = FakeChatRepository(me: 2);
    cache = MemorySnapshotCache();
    vault = MemorySnapshotCache();
    media = MemoryMediaStore();
    chime = _CountingChime();
  });

  test('signing in reads المجلس, his thread and the lists before they are opened, so they open offline', () async {
    server.post(3, hall, 'في المجلس');
    server.post(1, const ChatRoomKey.board(2), 'من الإدارة');
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await pumpEventQueue();

    server.offline = true;
    expect(chat.messagesOf(hall).single.body, 'في المجلس');
    expect(chat.messagesOf(const ChatRoomKey.board(2)).single.body, 'من الإدارة');
    expect(chat.board, isNotNull);
  });

  test('a message sent without a connection shows at once, waits, and is sent once with its key', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);

    server.offline = true;
    expect(await chat.send(hall, '  السلام عليكم  '), isNull);
    final shown = chat.messagesOf(hall).single;
    expect(shown.pending, isTrue);
    expect(shown.mine, isTrue);
    expect(shown.body, 'السلام عليكم');
    expect(server.count, 0);

    // The answer of the first try is lost: the second try must not post twice.
    server
      ..offline = false
      ..loseNextAnswer = true;
    await chat.flush();
    expect(server.count, 1);
    expect(chat.hasUnsent, isTrue);
    await chat.poll();
    expect(server.count, 1);
    expect(chat.hasUnsent, isFalse);
    final row = chat.messagesOf(hall).single;
    expect(row.pending, isFalse);
    expect(row.body, 'السلام عليكم');
  });

  test('a refusal is answered at once and nothing is kept', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    server.refuseNext = 'الرسالة أطول من 1000 حرف.';
    expect(await chat.send(hall, 'طويلة'), 'الرسالة أطول من 1000 حرف.');
    expect(chat.messagesOf(hall), isEmpty);
    expect(chat.ops, isEmpty);
  });

  test('a message refused later, after waiting offline, stays with its reason until tried again or dropped', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    server.offline = true;
    await chat.send(hall, 'أولى');
    server
      ..offline = false
      ..refuseNext = 'أرسلت رسائل كثيرة في وقت قصير، انتظر قليلاً.';
    await chat.flush();
    final m = chat.messagesOf(hall).single;
    expect(m.refused, 'أرسلت رسائل كثيرة في وقت قصير، انتظر قليلاً.');
    expect(await chat.retry(m.pendingKey!), isNull);
    expect(chat.ops, isEmpty);
    expect(server.count, 1);
  });

  test('a deletion made offline shows at once and is sent later; an unsent message is simply dropped', () async {
    final posted = server.post(3, hall, 'رسالة عمر');
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    final mine = (await server.send(hall, body: 'خطأ', key: 'k1'));
    await chat.loadRoom(hall);

    server.offline = true;
    expect(await chat.delete(chat.messagesOf(hall).last), isNull);
    expect(chat.messagesOf(hall).last.deleted, isTrue);
    await chat.send(hall, 'لن تُرسل');
    await chat.delete(chat.messagesOf(hall).last);
    expect(chat.messagesOf(hall).map((m) => m.body), ['رسالة عمر', '']);

    server.offline = false;
    await chat.flush();
    expect(chat.hasUnsent, isFalse);
    expect(server.count, 2);
    final rows = await server.messages(hall);
    expect(rows.firstWhere((m) => m.id == mine.id).deleted, isTrue);
    expect(rows.firstWhere((m) => m.id == posted.id).deleted, isFalse);
  });

  test('counts what waits, rings only when it rises and the chat is not open, and a read room stops counting', () async {
    server.post(3, hall, 'قديمة');
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await pumpEventQueue(); // the first count, made on opening
    expect(chat.unread.count, 1);
    expect(chime.rang, 0); // never for the first count

    server.post(3, hall, 'جديدة');
    server.post(1, const ChatRoomKey.board(2), 'من الإدارة');
    server.post(3, const ChatRoomKey.direct(2), 'خاصة');
    await chat.poll();
    expect(chat.unread.count, 4);
    expect(chat.unread.hall, 2);
    expect(chat.unread.board, {2: 1});
    expect(chat.unread.direct, {3: 1});
    expect(chat.unread.private, 2);
    expect(chime.rang, 1);

    chat.screenOpen = true;
    server.post(4, hall, 'ثالثة');
    await chat.poll();
    expect(chime.rang, 1); // the chat is open: no sound

    await chat.loadRoom(hall);
    chat.markRoomRead(hall, chat.messagesOf(hall).last.id);
    expect(chat.unread.hall, 0);
    await chat.poll();
    expect(chat.unread.hall, 0);
    expect(chat.unread.private, 2);
    expect(chat.marks.hall, chat.messagesOf(hall).last.id);
    // Reading المجلس sees what came before it: the tab's circle goes, and the
    // private section keeps its own count until they are read.
    expect(chat.unread.count, 0);
  });

  test('polling an open room brings only what is new, and a sweep sees a deletion or a cleared thread', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    final first = server.post(3, hall, 'أ');
    await chat.loadRoom(hall);
    expect(await chat.pollRoom(hall), isFalse);

    server.post(4, hall, 'ب');
    expect(await chat.pollRoom(hall), isTrue);
    expect(chat.messagesOf(hall).map((m) => m.body), ['أ', 'ب']);

    server.remove(first.id);
    expect(await chat.pollRoom(hall), isFalse); // only from the last one on
    expect(await chat.pollRoom(hall, sweep: true), isTrue);
    expect(chat.messagesOf(hall).first.deleted, isTrue);

    const board = ChatRoomKey.board(2);
    server.post(1, board, 'رد');
    await chat.loadRoom(board);
    expect(chat.messagesOf(board), hasLength(1));
    server.wipeBoard(2);
    expect(await chat.pollRoom(board, sweep: true), isTrue);
    expect(chat.messagesOf(board), isEmpty);
  });

  test('the rooms read last open offline after a restart; signing out leaves only the unsent', () async {
    server.post(3, hall, 'محفوظة');
    var chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);
    await chat.loadLists();
    await pumpEventQueue();

    server.offline = true;
    chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    expect(chat.messagesOf(hall).single.body, 'محفوظة');
    expect(chat.peers!.map((p) => p.name), containsAll(['عمر', 'زيد']));

    await chat.send(hall, 'تنتظر');
    await chat.clear();
    expect(chat.messagesOf(hall), isEmpty);
    expect(await vault.named('chat_2').read(), isNull);

    chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    expect(chat.messagesOf(hall).map((m) => m.body), ['تنتظر']);
    expect(chat.messagesOf(hall).single.pending, isTrue);
  });

  test('another account starts empty and never sees what the first one kept', () async {
    server.post(3, const ChatRoomKey.direct(2), 'بيننا');
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(const ChatRoomKey.direct(3));
    expect(chat.messagesOf(const ChatRoomKey.direct(3)), hasLength(1));

    server.me = 4;
    await chat.attach(_me(4, 'viewer', 'زيد'));
    expect(chat.messagesOf(const ChatRoomKey.direct(3)), isEmpty);
    await chat.loadRoom(const ChatRoomKey.direct(3));
    expect(chat.messagesOf(const ChatRoomKey.direct(3)), isEmpty);
  });

  test('a recording waits on the device, is sent with its message, and plays from the device after', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);
    server.offline = true;
    await chat.sendVoice(hall, [1, 2, 3], 'voice.m4a', 4200);
    final waiting = chat.messagesOf(hall).single;
    expect(waiting.isVoice, isTrue);
    expect(waiting.voiceMs, 4200);
    expect((await chat.voiceOf(waiting)).path, isNotNull);

    server.offline = false;
    await chat.flush();
    final sent = chat.messagesOf(hall).single;
    expect(sent.pending, isFalse);
    expect(sent.hasVoice, isTrue);
    expect(media.named('chat_unsent_2').files, isEmpty);
    server.offline = true;
    expect((await chat.voiceOf(sent)).path, 'memory/${sent.id}');
  });

  test('the administration clears one thread or all of them, at once and offline too', () async {
    server
      ..post(2, const ChatRoomKey.board(), 'سؤال علي')
      ..post(3, const ChatRoomKey.board(), 'سؤال عمر')
      ..post(2, hall, 'في المجلس');
    server.me = 1;
    final chat = open();
    await chat.attach(_me(1, 'super_admin', 'مدير'));
    await chat.loadLists();
    expect(chat.board!.map((t) => t.name), ['عمر', 'علي']);

    final (n, error) = await chat.clearThread(2);
    expect((n, error), (1, null));
    expect(chat.board!.map((t) => t.name), ['عمر']);

    server.offline = true;
    await chat.clearAll();
    expect(chat.board, isEmpty);
    server.offline = false;
    await chat.flush();
    expect(server.count, 1); // المجلس stays
  });

  test('a picture waits on the device with its words, is sent once, and shows from the device after', () async {
    // Owner, 2026-12-25: «امكانية لاظافة ورفع صور وارسالها في المحادثات».
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);
    server.offline = true;
    expect(await chat.sendImage(hall, [7, 7, 7], 'photo.jpg', caption: '  صورة الجد  '), isNull);
    final waiting = chat.messagesOf(hall).single;
    expect((waiting.pending, waiting.isImage, waiting.body), (true, true, 'صورة الجد'));
    expect(chat.imagePathOf(waiting), isNotNull); // shown from the device while it waits
    expect(server.count, 0);

    // The answer of the first try is lost: the picture is not posted twice.
    server
      ..offline = false
      ..loseNextAnswer = true;
    await chat.flush();
    await chat.poll();
    expect(server.count, 1);
    expect(chat.hasUnsent, isFalse);
    final sent = chat.messagesOf(hall).single;
    expect((sent.pending, sent.hasImage, sent.body), (false, true, 'صورة الجد'));
    expect(server.sentImages.single.name, 'photo.jpg');
    expect(server.sentImages.single.bytes, [7, 7, 7]);
    expect(media.named('chat_unsent_2').files, isEmpty);

    // His own picture is kept from what he sent, never downloaded back.
    server.offline = true;
    expect(await chat.fetchImage(sent), 'memory/${sent.id}');
    expect(await chat.fetchImage(sent, thumb: true), 'memory/${sent.id}');
    expect(server.imageReads, isEmpty);
  });

  test('pictures that come: the thumbnails first, then the pictures, each fetched once; a deleted one leaves the device', () async {
    server
      ..post(3, hall, 'انظر', image: [5])
      ..post(3, hall, '', image: [6]);
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);
    await pumpEventQueue();
    expect(server.imageReads, [(2, true), (1, true), (2, false), (1, false)]);
    final first = chat.messagesOf(hall).first;
    expect(chat.imagePathOf(first, thumb: true), 'memory/1_t');
    expect(chat.imagePathOf(first), 'memory/1');
    final files = media.named('chat_image_2').files;
    expect(files['1_t'], [5, 1]);
    expect(files['1'], [5, 2]);

    // Asked for twice at once, a picture is downloaded once.
    final third = server.post(3, hall, '', image: [8]);
    server.imageReads.clear();
    final paths = await Future.wait([chat.fetchImage(third), chat.fetchImage(third)]);
    expect(paths, ['memory/3', 'memory/3']);
    expect(server.imageReads, [(3, false)]);

    // Someone else deletes it: its picture goes from the device at the next sweep.
    server.remove(1);
    await chat.pollRoom(hall, sweep: true);
    await pumpEventQueue();
    expect(chat.messagesOf(hall).first.deleted, isTrue);
    expect(files.keys, isNot(contains('1')));
    expect(files.keys, isNot(contains('1_t')));
    expect(files.keys, contains('2'));
  });

  test('his own picture deleted, sent or waiting, leaves the device', () async {
    final chat = open();
    await chat.attach(_me(2, 'member', 'علي'));
    await chat.loadRoom(hall);
    await chat.sendImage(hall, [1], 'a.png');
    final sent = chat.messagesOf(hall).single;
    final files = media.named('chat_image_2').files;
    expect(files.keys, contains('${sent.id}'));
    expect(await chat.delete(sent), isNull);
    await pumpEventQueue();
    expect(files, isEmpty);
    expect(chat.messagesOf(hall).single.deleted, isTrue);

    server.offline = true;
    await chat.sendImage(hall, [2], 'b.png');
    final waiting = chat.messagesOf(hall).last;
    expect(media.named('chat_unsent_2').files, hasLength(1));
    await chat.delete(waiting);
    expect(media.named('chat_unsent_2').files, isEmpty);
    expect(chat.messagesOf(hall), hasLength(1));
  });

  test('a thread the administration clears leaves no pictures on its device', () async {
    server
      ..post(2, const ChatRoomKey.board(), 'صورة علي', image: [4])
      ..post(3, const ChatRoomKey.board(), 'صورة عمر', image: [5]);
    server.me = 1;
    final chat = open();
    await chat.attach(_me(1, 'super_admin', 'مدير'));
    await chat.loadRoom(const ChatRoomKey.board(2));
    await chat.loadRoom(const ChatRoomKey.board(3));
    await pumpEventQueue();
    final files = media.named('chat_image_1').files;
    expect(files.keys, containsAll(['1', '1_t', '2', '2_t']));

    await chat.clearThread(2);
    await pumpEventQueue();
    expect(files.keys, unorderedEquals(['2', '2_t']));
    await chat.clearAll();
    await pumpEventQueue();
    expect(files, isEmpty);
  });
}
