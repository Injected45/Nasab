import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/chat_chime.dart';
import 'package:nasab_app/chat/chat_models.dart';
import 'package:nasab_app/chat/chat_store.dart';
import 'package:nasab_app/data/media_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/me.dart';

import '../fakes/fake_auth_api.dart';
import '../fakes/fake_chat_repository.dart';
import '../helpers.dart';

const hall = ChatRoomKey.hall();

/// The number in the tab's red circle, or null when there is none.
String? tabCircle(WidgetTester tester) {
  final badge = find.ancestor(of: find.byIcon(Icons.forum_outlined), matching: find.byType(Badge));
  final shown = badge.evaluate().isEmpty ? find.ancestor(of: find.byIcon(Icons.forum_rounded), matching: find.byType(Badge)) : badge;
  final b = tester.widget<Badge>(shown.first);
  return b.isLabelVisible ? (b.label as Text).data : null;
}

/// A bell tick, then a settled screen.
Future<void> tick(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 7));
  await tester.pumpAndSettle();
}

void main() {
  // Owner, 2026-12-21: «هذا الرقم والدائره موجوده حتي بعد فتح المحادثات اريدك ان
  // تجعلها تختفي عن الشخص الذي يفتح المحادثات ويقرأ».
  testWidgets('opening المحادثات takes the circle off the tab; the section keeps its count until it is read', (tester) async {
    final server = FakeChatRepository(me: 1) // the administration
      ..post(2, const ChatRoomKey.board(), 'سؤال من علي')
      ..post(3, hall, 'مرحبا');
    await pumpApp(tester, chat: ChatStore(repo: server));
    await tick(tester);
    expect(tabCircle(tester), '2');

    await tester.tap(find.text('المحادثات').last);
    await tick(tester);
    expect(tabCircle(tester), isNull);
    // «الرسائل الخاصة» still says where the unread one is.
    expect(find.descendant(of: find.byType(SegmentedButton<Object>), matching: find.text('1')), findsNothing);
    expect(find.text('1'), findsOneWidget);

    // Elsewhere, only what comes after shows on the tab.
    await tester.tap(find.text('الرئيسية').last);
    await tester.pumpAndSettle();
    server.post(4, hall, 'جديدة');
    await tick(tester);
    expect(tabCircle(tester), '1');

    // Opening it again: gone; reading the thread: its count goes too.
    await tester.tap(find.text('المحادثات').last);
    await tick(tester);
    expect(tabCircle(tester), isNull);
    await tester.tap(find.text('الرسائل الخاصة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('علي'));
    await tick(tester);
    await tester.tap(find.byTooltip('رجوع').last);
    await tick(tester);
    expect(find.text('1'), findsNothing);
    expect(tabCircle(tester), isNull);
  });

  test('an answer counted before a room was read does not bring its count back', () async {
    final server = FakeChatRepository(me: 2, users: {1: 'مدير', 2: 'علي', 3: 'عمر'})..post(3, hall, 'مرحبا');
    final chat = ChatStore(
      repo: server,
      cache: MemorySnapshotCache(),
      vault: MemorySnapshotCache(),
      media: MemoryMediaStore(),
      chime: _Quiet(),
    );
    await chat.attach(Me.fromJson({...meFor('member'), 'id': 2, 'name': 'علي'}));
    await chat.poll();
    expect(chat.unread.hall, 1);
    await chat.loadRoom(hall);

    // The bell asks; while its answer is on the way, المجلس is read.
    server.holdUnread = Completer<void>();
    final asked = chat.poll();
    chat.markRoomRead(hall, chat.messagesOf(hall).last.id);
    expect((chat.unread.hall, chat.unread.count), (0, 0));
    final reads = server.reads;
    server.holdUnread!.complete();
    server.holdUnread = null;
    await asked;
    await Future<void>.delayed(Duration.zero);
    await chat.poll();
    expect((chat.unread.hall, chat.unread.count), (0, 0));
    expect(server.reads, greaterThan(reads)); // asked again, against the new marks
  });
}

class _Quiet extends ChatChime {
  @override
  Future<void> play() async {}
}
