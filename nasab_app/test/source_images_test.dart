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
}
