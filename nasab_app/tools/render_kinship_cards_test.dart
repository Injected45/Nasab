// Renders the kinship card of chosen pairs from the real tree to PNG files
// (1320 × 2868, the iPhone 16 Pro Max screen), for reviewing the design.
//
//   flutter test tools/render_kinship_cards_test.dart
//
// Kept outside test/ so it never runs with the suite. Output: NASAB_CARD_OUT,
// else D:/ai/Nasab-previews/kinship_card.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/widgets/family_card_view.dart';
import 'package:nasab_app/widgets/logo.dart';

import '../test/fixtures/real_tree.dart';

void main() {
  final out = Directory(Platform.environment['NASAB_CARD_OUT'] ?? 'D:/ai/Nasab-previews/kinship_card');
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

  // (file name, first person, second person, which of their ties)
  final cases = <(String, int, int, int)>[
    ('01_father_son', 216, 205, 0),
    ('02_full_brothers', 216, 214, 0),
    ('03_half_brothers', 216, 206, 0),
    ('04_cousins_282_216', 282, 216, 0),
    ('05_mother_side', 282, 216, 1),
    ('06_baras_prophet', 66, 4, 0),
    ('07_today_prophet', 216, 4, 0),
    ('08_kaab_line_of_43', 77, 187, 0),
    ('09_5_and_39', 190, 301, 1),
    ('10_9_and_39', 191, 305, 1),
    ('11_9_and_23', 64, 305, 1),
    ('12_3_and_24', 29, 123, 1),
    ('13_7_and_12', 44, 303, 1),
    ('14_husband_wife', 205, 174, 0),
    ('15_5_and_5', 26, 301, 0),
  ];

  for (final (name, a, b, n) in cases) {
    testWidgets('render $name', (tester) async {
      debugDisableShadows = false;
      tester.view.physicalSize = const Size(1320, 2868);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final report = g.kinshipReport(a, b);
      final r = report.relations[n < report.relations.length ? n : 0];
      debugPrint('$name: ${report.relations.length} ties; ${r.term} (${r.stepsA}/${r.stepsB})');
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Amiri'),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: KinshipCardView(relation: r, a: g.byId(a)!, b: g.byId(b)!, genealogy: g),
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
        expect((img.width, img.height), (1320, 2868));
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('${out.path}/$name.png').writeAsBytesSync(bytes!);
      debugDisableShadows = true;
    });
  }
}
