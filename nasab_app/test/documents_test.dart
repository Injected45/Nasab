import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/media_store.dart';
import 'package:nasab_app/data/offline_pack.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/family_document.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/documents_screen.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/outbox.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';
import 'helpers.dart';

/// «الوثائق والمصادر» (owner, 2026-12-24): pictures of the family's documents
/// that every member reads; the super admin adds, edits and deletes them.
void main() {
  final tree = FamilyDocument(
    id: 1,
    title: 'مشجرة العائلة بخط اليد',
    note: 'كتبها الجد، ووُجدت عند أحد الأحفاد',
    personIds: const [6, 7],
    ext: 'jpg',
    createdAt: DateTime(2026, 12, 24),
  );

  Future<void> openDocuments(WidgetTester tester) async {
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tree-documents')));
    await tester.pumpAndSettle();
  }

  group('the page', () {
    testWidgets('the super admin adds one from the tree tab, named on a person card', (tester) async {
      final real = DocumentsScreen.pick;
      addTearDown(() => DocumentsScreen.pick = real);
      DocumentsScreen.pick = () async => ('tree.JPG', Uint8List.fromList([1, 2, 3]));
      final repo = FakeFamilyRepository();
      await pumpApp(tester, repo: repo, size: const Size(430, 1400));
      await openDocuments(tester);
      expect(find.text('لا توجد وثائق بعد. أضف أول وثيقة بزر «إضافة وثيقة».'), findsOneWidget);

      await tester.tap(find.byKey(const Key('document-add')));
      await tester.pumpAndSettle();
      // Typed on an Arabic keyboard; the app keeps its digits 0-9.
      await tester.enterText(find.byKey(const Key('document-title')), 'مشجرة سنة ١٣٧٠');
      await tester.enterText(find.byKey(const Key('document-note')), 'بخط الجد');
      await tester.tap(find.byKey(const Key('document-add-name')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#7'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('document-name-7')), findsOneWidget);
      await tester.tap(find.byKey(const Key('document-save')));
      await tester.pumpAndSettle();

      final saved = repo.documentList.single;
      expect((saved.title, saved.note, saved.ext), ('مشجرة سنة 1370', 'بخط الجد', 'jpg'));
      expect(saved.personIds, [7]);
      expect(repo.uploaded['doc_${saved.id}'], [1, 2, 3]);
      expect(find.byType(DocumentFormScreen), findsNothing);
      expect(find.text('مشجرة سنة 1370'), findsOneWidget);
      expect(find.text('الأسماء الواردة: المهدي'), findsOneWidget);

      // On المهدي's card, under «صور المصادر».
      openPerson(tester.element(find.byType(DocumentsScreen)), 7);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('من الوثائق والمصادر'), 300, scrollable: find.byType(Scrollable).last);
      expect(find.text('من الوثائق والمصادر'), findsOneWidget);
      await tester.ensureVisible(find.byKey(ValueKey('person-document-${saved.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('person-document-${saved.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(DocumentScreen), findsOneWidget);
      expect(find.text('بخط الجد'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a member reads them, zooms in, and opens a name, but changes nothing', (tester) async {
      final repo = FakeFamilyRepository()..documentList = [tree];
      await pumpApp(tester, role: 'member', repo: repo, size: const Size(430, 1400));
      await openDocuments(tester);
      expect(find.byKey(const Key('document-add')), findsNothing);
      expect(find.text('مشجرة العائلة بخط اليد'), findsOneWidget);
      expect(find.text('الأسماء الواردة: عبدالله، المهدي'), findsOneWidget);

      await tester.tap(find.text('مشجرة العائلة بخط اليد'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<InteractiveViewer>(find.byKey(const Key('document-viewer')));
      expect(viewer.maxScale, 8);
      expect(find.text('كتبها الجد، ووُجدت عند أحد الأحفاد'), findsOneWidget);
      expect(find.byKey(const Key('document-edit')), findsNothing);
      expect(find.byKey(const Key('document-delete')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('document-person-7')));
      await tester.pumpAndSettle();
      expect(find.byType(PersonDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the super admin edits the names and the title, then deletes it', (tester) async {
      final repo = FakeFamilyRepository()..documentList = [tree];
      await pumpApp(tester, repo: repo, size: const Size(430, 1400));
      await openDocuments(tester);
      await tester.tap(find.text('مشجرة العائلة بخط اليد'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('document-edit')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('document-name-6')), matching: find.byIcon(Icons.close_rounded)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('document-title')), 'مشجرة قديمة');
      await tester.tap(find.byKey(const Key('document-save')));
      await tester.pumpAndSettle();
      expect(repo.writes.last, {
        'document': 1,
        'fields': {'title': 'مشجرة قديمة', 'person_ids': [7]},
      });
      expect(find.text('مشجرة قديمة'), findsOneWidget);

      await tester.tap(find.byKey(const Key('document-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('document-delete-confirm')));
      await tester.pumpAndSettle();
      expect(repo.documentList, isEmpty);
      expect(find.byType(DocumentScreen), findsNothing);
      expect(find.text('لا توجد وثائق بعد. أضف أول وثيقة بزر «إضافة وثيقة».'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a title is needed, and a picture over 20 MB is refused before the form', (tester) async {
      final real = DocumentsScreen.pick;
      addTearDown(() => DocumentsScreen.pick = real);
      DocumentsScreen.pick = () async => ('big.jpg', Uint8List(FamilyDocument.maxBytes + 1));
      final repo = FakeFamilyRepository();
      await pumpApp(tester, repo: repo, size: const Size(430, 1400));
      await openDocuments(tester);
      await tester.tap(find.byKey(const Key('document-add')));
      await tester.pumpAndSettle();
      expect(find.text('الصورة أكبر من 20 ميغابايت. اختر صورة أصغر.'), findsOneWidget);
      expect(find.byType(DocumentFormScreen), findsNothing);

      DocumentsScreen.pick = () async => ('p.png', Uint8List.fromList([1]));
      await tester.tap(find.byKey(const Key('document-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('document-save')));
      await tester.pumpAndSettle();
      expect(find.text('اكتب عنوان الوثيقة.'), findsOneWidget);
      expect(repo.documentList, isEmpty);
    });
  });

  group('without a connection', () {
    late FakeFamilyRepository repo;
    late MemoryMediaStore media;
    late MemorySnapshotCache cache;
    late MemorySnapshotCache vault;

    setUp(() {
      repo = FakeFamilyRepository();
      media = MemoryMediaStore();
      cache = MemorySnapshotCache();
      vault = MemorySnapshotCache();
    });

    Future<FamilyStore> open({String role = 'super_admin'}) async {
      repo.role = role;
      final me = Me.fromJson({...meFor(role), 'id': 1});
      final s = FamilyStore(repo: repo, cache: cache, vault: vault, media: media)..attachMe(me);
      await s.start(owner: me.cacheOwner, preferredSelectedId: 7);
      await s.mediaSettled();
      return s;
    }

    Future<void> reconnect(FamilyStore s) async {
      repo.offline = false;
      await s.refresh();
      await s.mediaSettled();
    }

    test('one uploaded online shows at once from the device, never downloaded back', () async {
      final s = await open();
      final before = repo.fetched.length;
      final r = await s.uploadDocument([7, 7], 'a.jpg', title: 'وثيقة');
      expect((r.ok, r.message), (true, 'تم رفع الوثيقة.'));
      await s.mediaSettled();
      expect(s.documents.single.path, isNotNull);
      expect(media.files['doc_1'], [7, 7]);
      // Only its light thumbnail, for the lists.
      expect([for (final f in repo.fetched.skip(before)) (f.id, f.thumb)], [(1, true)]);
      expect(s.documents.single.thumbPath, isNotNull);
    });

    test('the light thumbnails come first, then the pictures, and the lists read them from the device', () async {
      repo.documentList = [tree];
      repo.persons[7] = repo.persons[7]!.copyWith(images: const [SourceImage(id: 3, title: 'صفحة')]);
      final s = await open(role: 'member');
      expect([for (final f in repo.fetched.take(4)) (f.kind.name, f.id, f.thumb)], [
        ('document', 1, true),
        ('image', 3, true),
        ('document', 1, false),
        ('image', 3, false),
      ]);
      expect({for (final f in repo.fetched.skip(4)) f.kind}, {MediaKind.narration}, reason: 'the recordings last');
      expect(s.documents.single.thumbPath, 'memory/doc_1_t');
      expect(s.documents.single.picture.thumbPath, 'memory/doc_1_t');
      expect(s.withFiles(repo.persons[7]!).images.single.thumbPath, 'memory/img_3_t');
    });

    test('a device that keeps no files (the web) shows it by the link the answer brings', () async {
      repo.role = 'super_admin';
      final me = Me.fromJson({...meFor('super_admin'), 'id': 1});
      final s = FamilyStore(repo: repo, cache: cache, vault: vault)..attachMe(me);
      await s.start(owner: me.cacheOwner, preferredSelectedId: 7);
      await s.uploadDocument([7], 'a.jpg', title: 'وثيقة');
      expect(s.documents.single.path, isNull);
      expect(s.documents.single.url, 'https://api.test/document-files/1');
    });

    test('every account keeps the documents and their pictures for offline', () async {
      repo.documentList = [tree];
      repo.uploaded['doc_1'] = [9, 9];
      final s = await open(role: 'member');
      expect(s.documents.single.title, 'مشجرة العائلة بخط اليد');
      expect(s.documents.single.path, isNotNull);
      expect(media.files['doc_1'], [9, 9]);
      expect(s.documentsOf(7).single.id, 1);
      expect(s.documentsOf(4), isEmpty);

      repo.offline = true;
      final again = await open(role: 'member');
      expect(again.documents.single.path, isNotNull, reason: 'read from the device');

      // Deleted on the server: the copy goes too.
      repo
        ..offline = false
        ..documentList = [];
      await again.refresh();
      await again.mediaSettled();
      expect(again.documents, isEmpty);
      expect(media.files.containsKey('doc_1'), isFalse);
    });

    test('an upload shows at once, survives a restart, follows a name added offline, and is sent once', () async {
      final s = await open();
      repo.offline = true;
      await s.refresh();
      await s.addPerson(const Person(id: 0, firstName: 'يوسف', fatherId: 7));
      final local = s.selectedId;
      expect(isLocalId(local), isTrue);
      final r = await s.uploadDocument([4, 5], 'scan.PNG', title: 'وثيقة', personIds: [7, local]);
      expect((r.ok, r.message), (true, kSavedOnDevice));
      expect(s.documents.single.title, 'وثيقة');
      expect(s.documents.single.path, endsWith('.png'));
      expect(s.documentsOf(local).single.title, 'وثيقة');

      final again = await open();
      expect(again.documents.single.title, 'وثيقة');
      await reconnect(again);
      expect([for (final o in again.unsent) '${o.kind.name}: ${o.error}'], isEmpty);
      final yusuf = repo.persons.values.singleWhere((p) => p.firstName == 'يوسف');
      final saved = repo.documentList.single;
      expect(saved.personIds, [7, yusuf.id]..sort());
      expect(repo.uploaded['doc_${saved.id}'], [4, 5]);
      expect(media.files['doc_${saved.id}'], [4, 5], reason: 'kept without downloading it back');
      expect(media.named('unsent_1').files, isEmpty);
      expect(repo.writes.where((w) => w.containsKey('document')).length, 1);
      expect(again.documentsOf(yusuf.id).single.id, saved.id);
    });

    test('an edit and a deletion wait offline; one never sent is simply dropped', () async {
      repo.documentList = [tree];
      final s = await open();
      repo.offline = true;
      await s.refresh();
      expect((await s.updateDocument(1, {'title': 'مشجرة'})).ok, isTrue);
      expect(s.documents.single.title, 'مشجرة');
      await s.uploadDocument([1], 'b.jpg', title: 'لم تُرسل');
      expect(s.documents.map((d) => d.title), ['لم تُرسل', 'مشجرة']);
      final unsent = s.documents.first.id;
      expect((await s.deleteDocument(unsent)).message, 'تم حذف الوثيقة.');
      expect(s.unsent.where((o) => o.kind == OpKind.uploadDocument), isEmpty);
      await s.deleteDocument(1);
      expect(s.documents, isEmpty);

      await reconnect(s);
      expect([for (final o in s.unsent) '${o.kind.name}: ${o.error}'], isEmpty);
      expect(repo.documentList, isEmpty);
      expect(repo.writes, [
        {'document': 1, 'fields': {'title': 'مشجرة'}},
        {'deleted_document': 1},
      ]);
    });

    test('a member may not add one, even offline', () async {
      final s = await open(role: 'member');
      repo.offline = true;
      await s.refresh();
      final r = await s.uploadDocument([1], 'a.jpg', title: 'وثيقة');
      expect((r.ok, r.message), (false, kDocumentsAdminOnly));
      expect(s.unsent, isEmpty);
      expect(s.documents, isEmpty);
    });
  });
}
