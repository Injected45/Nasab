import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/chat_models.dart';
import 'package:nasab_app/chat/chat_store.dart';

import '../fakes/fake_chat_repository.dart';
import '../helpers.dart';

const hall = ChatRoomKey.hall();

Future<void> openChat(WidgetTester tester) async {
  await tester.tap(find.text('المحادثات').last);
  await tester.pumpAndSettle();
}

Future<void> say(WidgetTester tester, String text) async {
  await tester.enterText(find.widgetWithText(TextField, 'اكتب رسالتك…'), text);
  await tester.tap(find.byTooltip('إرسال'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a subscriber: المجلس, his thread with the administration and his conversations with the others', (tester) async {
    // The signed-in test account is id 1; here it is a subscriber and 9 is the administration.
    final server = FakeChatRepository(me: 1, users: {1: 'مدير', 2: 'علي', 3: 'عمر', 9: 'المشرف العام'}, staff: {9})
      ..post(3, hall, 'مرحبا بالجميع');
    await pumpApp(tester, role: 'member', chat: ChatStore(repo: server));

    // The tab counts what waits.
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
    await openChat(tester);
    expect(find.textContaining('مرحبا بالجميع', findRichText: true), findsOneWidget);
    // Owner, 2026-12-23: the keyboard of the chat opens in Arabic.
    expect(tester.widget<TextField>(find.byType(TextField)).hintLocales, const [Locale('ar')]);
    expect(find.text('عمر'), findsOneWidget); // the author's name above his bubble

    await say(tester, 'وعليكم السلام');
    expect(find.textContaining('وعليكم السلام', findRichText: true), findsOneWidget);
    expect((await server.messages(hall)).last.body, 'وعليكم السلام');

    await tester.tap(find.text('محادثة خاصة'));
    await tester.pumpAndSettle();
    expect(find.text('مراسلة الإدارة'), findsOneWidget);
    expect(find.text('هذه المحادثة بينكما وحدكما — لا تظهر للإدارة'), findsOneWidget);
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('المشرف العام'), findsNothing); // the administration is not a subscriber to write to

    await tester.tap(find.text('علي'));
    await tester.pumpAndSettle();
    await say(tester, 'بيني وبينك');
    final direct = await server.messages(const ChatRoomKey.direct(2));
    expect(direct.single.body, 'بيني وبينك');
    expect(await server.messages(hall), hasLength(2)); // nothing of it in المجلس

    await tester.tap(find.byTooltip('رجوع').last); // the conversation's, below the page's own
    await tester.pumpAndSettle();
    await tester.tap(find.text('مراسلة الإدارة'));
    await tester.pumpAndSettle();
    expect(find.text('لا رسائل خاصة بعد — اكتب للإدارة وسيصلك الرد هنا'), findsOneWidget);
    await say(tester, 'عندي سؤال');
    server.me = 9;
    expect((await server.board()).single.name, 'مدير');
  });

  testWidgets('the administration: the inbox of every thread, answering one and clearing it', (tester) async {
    final server = FakeChatRepository(me: 1)
      ..post(2, const ChatRoomKey.board(), 'سؤال من علي')
      ..post(3, const ChatRoomKey.direct(2), 'لا تراها الإدارة');
    await pumpApp(tester, chat: ChatStore(repo: server));
    await openChat(tester);

    await tester.tap(find.text('الرسائل الخاصة'));
    await tester.pumpAndSettle();
    expect(find.text('مسح كل الرسائل الخاصة'), findsOneWidget);
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('لا تراها الإدارة'), findsNothing);

    await tester.tap(find.text('علي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('سؤال من علي', findRichText: true), findsOneWidget);
    await say(tester, 'تفضل');
    expect((await server.messages(const ChatRoomKey.board(2))).last.fromStaff, isTrue);

    await tester.tap(find.text('مسح المحادثة'));
    await tester.pumpAndSettle();
    expect(find.text('مسح المحادثة مع علي؟'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'مسح'));
    await tester.pumpAndSettle();
    expect(find.text('مُسحت المحادثة (2 رسالة)'), findsOneWidget);
    expect(await server.messages(const ChatRoomKey.board(2)), isEmpty);
  });

  testWidgets('the administration writes first to a subscriber who never wrote; he reads it in «مراسلة الإدارة»', (tester) async {
    // Owner, 2026-12-21: «لم يظهر لي المشتركين لكي اراسلهم».
    final server = FakeChatRepository(me: 1); // the administration; علي 2, عمر 3, زيد 4
    await pumpApp(tester, chat: ChatStore(repo: server));
    await openChat(tester);

    await tester.tap(find.text('الرسائل الخاصة'));
    await tester.pumpAndSettle();
    expect(find.text('لا رسائل خاصة من المشتركين'), findsNothing);
    expect(find.text('مسح كل الرسائل الخاصة'), findsNothing); // nothing to clear yet
    expect(find.text('مراسلة مشترك: تصله رسالتك في «مراسلة الإدارة»'), findsOneWidget);
    for (final name in ['علي', 'عمر', 'زيد']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('مدير'), findsNothing); // not himself

    await tester.tap(find.text('عمر'));
    await tester.pumpAndSettle();
    expect(find.text('لا رسائل خاصة بعد — اكتب له وتصله في «مراسلة الإدارة»'), findsOneWidget);
    await say(tester, 'أهلا يا عمر');
    final sent = (await server.messages(const ChatRoomKey.board(3))).single;
    expect((sent.body, sent.fromStaff), ('أهلا يا عمر', true));

    // Back in the inbox he is a conversation now, listed once.
    await tester.tap(find.byTooltip('رجوع').last);
    await tester.pumpAndSettle();
    expect(find.text('عمر'), findsOneWidget);
    expect(find.text('مسح كل الرسائل الخاصة'), findsOneWidget);

    server.me = 3;
    expect((await server.messages(const ChatRoomKey.board())).single.body, 'أهلا يا عمر');
  });

  testWidgets('without a connection a message waits with a clock and goes when the line is back', (tester) async {
    final server = FakeChatRepository(me: 1);
    final chat = ChatStore(repo: server);
    await pumpApp(tester, chat: chat);
    await openChat(tester);
    await tester.pump(const Duration(seconds: 2));

    server.offline = true;
    await say(tester, 'بلا اتصال');
    expect(find.textContaining('بلا اتصال', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    expect(server.count, 0);

    server.offline = false;
    await tester.pump(const Duration(seconds: 7)); // the next tick of the bell sends it
    await tester.pumpAndSettle();
    expect(server.count, 1);
    expect(find.byIcon(Icons.schedule_rounded), findsNothing);
    expect(find.textContaining('بلا اتصال', findRichText: true), findsOneWidget);
  });
}
