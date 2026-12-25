import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/widgets/source_images_card.dart';

import 'fakes/fake_family_repository.dart';
import 'helpers.dart';

/// Source pictures (a page of a book or magazine) on the person page.
void main() {
  const page = SourceImage(id: 1, title: 'مجلة التراث', url: 'https://api.test/person-images/1');

  Future<void> open(WidgetTester tester, FakeFamilyRepository repo, {String role = 'super_admin'}) async {
    await pumpApp(tester, role: role, repo: repo, size: const Size(430, 2400));
    openPerson(tester.element(find.byType(Scaffold).first), 7);
    await tester.pumpAndSettle();
  }

  /// The fake's permissions do not follow the role: a member may only ask.
  FakeFamilyRepository asMember() =>
      FakeFamilyRepository()..can = const PersonCan(update: true, direct: false, addChild: true);

  FakeFamilyRepository withPage() {
    final repo = asMember();
    repo.persons[7] = repo.persons[7]!.copyWith(images: const [page]);
    return repo;
  }

  testWidgets('an admin uploads a named picture, then deletes it from the full screen view', (tester) async {
    final real = SourceImagesCard.pick;
    addTearDown(() => SourceImagesCard.pick = real);
    SourceImagesCard.pick = () async => ('page.jpg', Uint8List.fromList([1, 2, 3]));
    final repo = FakeFamilyRepository();
    await open(tester, repo);

    expect(find.text('لا توجد صور مصادر بعد'), findsOneWidget);
    await tester.tap(find.text('رفع صورة'));
    await tester.pumpAndSettle();
    // Typed on an Arabic keyboard; the app keeps its digits 0-9 (owner,
    // 2026-12-23).
    await tester.enterText(find.byKey(const Key('source-title')), 'كتاب الأنساب ص ١٢');
    await tester.tap(find.text('رفع'));
    await tester.pumpAndSettle();
    expect(repo.persons[7]!.images.single.title, 'كتاب الأنساب ص 12');
    expect(find.text('كتاب الأنساب ص 12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('source-image-1')));
    await tester.pumpAndSettle();
    expect(find.byType(SourceImageScreen), findsOneWidget);
    await tester.tap(find.byTooltip('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(repo.persons[7]!.images, isEmpty);
    expect(find.byType(SourceImageScreen), findsNothing);
    expect(find.text('لا توجد صور مصادر بعد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a member reads the pictures but cannot add or delete', (tester) async {
    await open(tester, withPage(), role: 'member');
    expect(find.text('صور المصادر'), findsOneWidget);
    expect(find.text('مجلة التراث'), findsOneWidget);
    expect(find.text('رفع صورة'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('source-image-1')));
    await tester.pumpAndSettle();
    expect(find.byType(SourceImageScreen), findsOneWidget);
    expect(find.byTooltip('حذف'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a member sees no empty card', (tester) async {
    await open(tester, asMember(), role: 'member');
    expect(find.text('صور المصادر'), findsNothing);
  });

  group('light copies (owner, 2026-12-25: «صور المصادر بطيئة جداً»)', () {
    String? fileOf(WidgetTester tester, Finder image) {
      var provider = tester.widget<Image>(image).image;
      if (provider is ResizeImage) provider = provider.imageProvider;
      return provider is FileImage ? provider.file.path : null;
    }

    Future<void> show(WidgetTester tester, SourceImage image, {bool thumb = false}) => tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 300,
          height: 400,
          child: SourcePicture(image, thumb: thumb, fit: BoxFit.contain, onMissing: () {}, missing: const Text('لا صورة')),
        ),
      ),
    );

    testWidgets('a small box reads the thumbnail kept on the device, else the picture kept there', (tester) async {
      await show(tester, const SourceImage(id: 1, title: '', path: 'memory/img_1', thumbPath: 'memory/img_1_t'), thumb: true);
      expect(fileOf(tester, find.byType(Image)), 'memory/img_1_t');

      await show(tester, const SourceImage(id: 1, title: '', path: 'memory/img_1', thumbUrl: 'https://api.test/t'), thumb: true);
      expect(fileOf(tester, find.byType(Image)), 'memory/img_1', reason: 'the device before the server');

      await show(tester, const SourceImage(id: 1, title: '', path: 'memory/img_1', thumbPath: 'memory/img_1_t'));
      expect(fileOf(tester, find.byType(Image)), 'memory/img_1', reason: 'the full screen reads the picture');
    });

    testWidgets('the large picture shows its thumbnail until it has come', (tester) async {
      await show(tester, const SourceImage(id: 1, title: '', url: 'https://api.test/v', thumbPath: 'memory/img_1_t'));
      final waiting = find.byKey(const Key('picture-waiting'));
      expect(waiting, findsOneWidget);
      expect(fileOf(tester, find.descendant(of: waiting, matching: find.byType(Image))), 'memory/img_1_t');
      expect(find.descendant(of: waiting, matching: find.byType(CircularProgressIndicator)), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await show(tester, const SourceImage(id: 2, title: '', url: 'https://api.test/v2', thumbUrl: 'https://api.test/t2'));
      final byLink = tester.widget<Image>(find.descendant(of: waiting, matching: find.byType(Image))).image;
      expect((byLink as NetworkImage).url, 'https://api.test/t2');
    });
  });
}
