import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/widgets/logo.dart';
import 'package:nasab_app/widgets/page_header.dart';

import 'fixtures/real_tree.dart';
import 'helpers.dart';

/// The top of the tree page (owner, 2026-12-26): the subscriber's name beside
/// the logo, as large as fits, never cut and never on two lines; «شجرة النسب»
/// over the views; what the account may do only in «الإدارة».
void main() {
  setUpAll(() async {
    await (FontLoader('Amiri')
          ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf')))
        .load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
  });
  final t = RealTree.load();

  const names = {
    'short': 'حسن علي',
    'long': 'المهدي عبدالله محمد أبوفراج',
    'longest': 'عبدالرحمن عبدالسلام عبدالعزيز عبدالمولى الشوبكي',
  };
  for (final MapEntry(key: label, value: name) in names.entries) {
    for (final (width, scale) in const [(320.0, 1.3), (393.0, 1.0), (430.0, 1.0), (800.0, 1.0)]) {
      testWidgets('the $label name is whole on one line at $width', (tester) async {
        tester.view.physicalSize = Size(width, 860);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final store = memoryStore(persons: t.persons, marriages: t.marriages, selectedId: 219);
        await tester.pumpWidget(await testApp(store, role: 'member', name: name));
        await tester.pumpAndSettle();
        await tester.tap(find.text('الشجرة').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final title = find.text(name);
        expect(title, findsOneWidget);
        final box = tester.getRect(title);
        final logo = tester.getRect(find.byType(NasabLogo).first);
        expect(box.left, greaterThanOrEqualTo(0));
        final screen = tester.getRect(find.ancestor(of: find.byType(NasabLogo).first, matching: find.byType(PageHeader)));
        expect(logo.right, screen.right - 18, reason: 'the logo is the first on the right');
        final back = tester.getRect(find.byType(HeaderBackButton));
        expect(back.top, greaterThan(logo.bottom), reason: 'the way back takes nothing from the name');
        final below = box.top >= logo.bottom;
        if (label != 'longest') expect(below, isFalse, reason: 'under the logo only where it would be too small beside it');
        if (!below) expect(box.right, lessThan(logo.left), reason: 'beside the logo');
        final line = tester.renderObject<RenderParagraph>(find.descendant(of: title, matching: find.byType(RichText)));
        expect(line.didExceedMaxLines, isFalse);
        expect(line.size.width, greaterThanOrEqualTo(line.getMaxIntrinsicWidth(double.infinity) - 0.5));
        expect(box.height / line.size.height * 24 * scale, greaterThan(16), reason: 'easy to read');

        expect(tester.getRect(find.text('شجرة النسب')).bottom, lessThanOrEqualTo(tester.getRect(find.text('السلسلة')).top));
        expect(find.textContaining('المحدد:'), findsNothing, reason: 'his own name is already beside the logo');
        store.select(205);
        await tester.pumpAndSettle();
        expect(find.text('المحدد: عبدالله'), findsOneWidget, reason: 'another name the views are about');
        store.select(219);
        await tester.pumpAndSettle();
        expect(find.text('يضيف بموافقة الإدارة'), findsNothing);

        final out = Platform.environment['NASAB_HEADER_OUT'];
        if (out != null) {
          debugDisableShadows = false;
          tester.binding.reassembleApplication().ignore();
          await tester.pump();
          await tester.runAsync(() => precacheImage(const AssetImage(NasabLogo.asset), tester.element(find.byType(NasabLogo).first)));
          await tester.pumpAndSettle();
          final view = tester.binding.renderViews.first;
          final bytes = await tester.runAsync(() async {
            final img = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size, pixelRatio: 2);
            return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
          });
          File('$out/${label}_${width.toInt()}.png').writeAsBytesSync(bytes!);
          if (label == 'long' && width == 393) {
            await tester.tap(find.byKey(const Key('anchor-prophet')));
            await tester.pumpAndSettle();
            final chosen = await tester.runAsync(() async {
              final img = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size, pixelRatio: 2);
              return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
            });
            File('$out/prophet_393.png').writeAsBytesSync(chosen!);
          }
          debugDisableShadows = true;
        }
      });
    }
  }
}
