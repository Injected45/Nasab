// Renders the top of every tab to PNG files, on a phone's width and with the
// phone's font size raised, for reviewing the header's design.
//
//   flutter test tools/render_tree_header_test.dart
//
// Kept outside test/ so it never runs with the suite. Output: NASAB_HEADER_OUT,
// else D:/ai/Nasab-previews/tree_header.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/widgets/logo.dart';

import '../test/fixtures/real_tree.dart';
import '../test/fixtures/scoped_tree.dart';
import '../test/helpers.dart';

void main() {
  final out = Directory(Platform.environment['NASAB_HEADER_OUT'] ?? 'D:/ai/Nasab-previews/tree_header');
  late RealTree t;

  setUpAll(() async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/flutter';
    final icons = File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    t = RealTree.load();
    out.createSync(recursive: true);
  });

  // (file name, role, scoped to المهدي up to أبوفراج, font scale, screen width, offline)
  final cases = <(String, String, bool, double, double, bool)>[
    ('member_large_font', 'member', true, 1.3, 393, false),
    ('member_normal_font', 'member', true, 1.0, 393, false),
    ('member_small_phone', 'member', true, 1.3, 360, true),
    ('admin_large_font', 'super_admin', false, 1.3, 393, false),
    ('admin_small_phone', 'super_admin', false, 1.15, 360, false),
  ];
  const tabs = ['الرئيسية', 'الشجرة', 'القرابة', 'المحادثات', 'الإدارة'];

  for (final (name, role, scoped, scale, width, offline) in cases) {
    testWidgets('render $name', (tester) async {
      const dpr = 2.75;
      tester.view.physicalSize = Size(width * dpr, 760 * dpr);
      tester.view.devicePixelRatio = dpr;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final cut = scoped
          ? cutTree(t.persons, t.marriages, self: 219, ceiling: 152)
          : (persons: t.persons, marriages: t.marriages, scope: null);
      final store = memoryStore(persons: cut.persons, marriages: cut.marriages, selectedId: 219);
      if (cut.scope != null) fakeOf(store).scope = cut.scope;

      final problems = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => problems.add(d.toString());
      try {
        await tester.pumpWidget(await testApp(store, role: role));
        await tester.pumpAndSettle();
        if (offline) {
          fakeOf(store).offline = true;
          await store.refresh();
          await tester.pumpAndSettle();
        }
        await tester.runAsync(() async {
          await precacheImage(const AssetImage(NasabLogo.asset), tester.element(find.byType(NasabLogo).first));
        });
        for (var i = 0; i < tabs.length; i++) {
          await tester.tap(find.text(tabs[i]).last);
          // The chat polls, so the page never settles: give each tab a second.
          for (var f = 0; f < 10; f++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          final view = tester.binding.renderViews.first;
          final layer = view.debugLayer! as OffsetLayer;
          final bytes = await tester.runAsync(() async {
            final img = await layer.toImage(Offset.zero & (view.size * dpr), pixelRatio: 1);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            return data!.buffer.asUint8List();
          });
          File('${out.path}/${name}_$i.png').writeAsBytesSync(bytes!);
        }
      } finally {
        FlutterError.onError = previous;
      }
      for (final p in problems) {
        final lines = p.split('\n');
        debugPrint('$name: ${lines.first}');
        for (final l in lines.where((l) => l.contains('relevant error-causing') || l.contains('lib/'))) {
          debugPrint('   $l');
        }
      }
    });
  }
}
