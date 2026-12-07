// Renders the family card of chosen persons from the real tree to PNG files
// (1320 × 2868, the iPhone 16 Pro Max screen), for reviewing the design.
//
//   flutter test tools/render_family_cards_test.dart
//
// Kept outside test/ so it never runs with the suite. Output: NASAB_CARD_OUT,
// else D:/ai/Nasab-previews/family_card.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/widgets/family_card_view.dart';
import 'package:nasab_app/widgets/logo.dart';

import '../test/fixtures/real_tree.dart';

void main() {
  final out = Directory(Platform.environment['NASAB_CARD_OUT'] ?? 'D:/ai/Nasab-previews/family_card');
  late Genealogy g;

  setUpAll(() async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
    out.createSync(recursive: true);
  });

  // (file name, person id)
  final cases = <(String, int)>[
    ('01_one_wife_ali', 33),
    ('02_two_wives_abdulaziz', 222),
    ('03_three_wives_mahmoud', 132),
    ('04_prophet_12_wives', 4),
    ('05_abdulmuttalib_19', 2),
    ('06_no_marriage_abdullah_16', 205),
    ('07_female_fatima', 29),
    ('08_two_sons_abd_manaf', 73),
  ];

  for (final (name, id) in cases) {
    testWidgets('render $name', (tester) async {
      debugDisableShadows = false;
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final p = g.byId(id)!;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Amiri'),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: FamilyCardView(card: FamilyCard.of(g, p), genealogy: g),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await precacheImage(const AssetImage(NasabLogo.asset), key.currentContext!);
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: FamilyCardView.pixelRatio);
        expect(img.width, 1320);
        expect(img.height, 2868);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('${out.path}/$name.png').writeAsBytesSync(bytes!);
      debugDisableShadows = true;
    });
  }
}
