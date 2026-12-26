import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/widgets/family_card_view.dart';

import 'fixtures/real_tree.dart';

/// Owner, 2026-12-26: «يكون حجم الخط المكتوب مناسب مع حجم الحاوية»: the name on
/// the card of a father or a wife fills it, in height or in width.
void main() {
  testWidgets('the names of the father and the wives fill their cards', (tester) async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final t = RealTree.load();
    final g = Genealogy(t.persons, t.marriages);
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final cards = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_PersonCard');
    for (final p in t.persons.where((p) => g.isUnder(p.id, Genealogy.husaynId))) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Amiri'),
          home: FamilyCardView(card: FamilyCard.of(g, p), genealogy: g),
        ),
      );
      expect(tester.takeException(), isNull, reason: '${p.id} ${p.firstName}');
      for (final card in cards.evaluate()) {
        final box = (card.renderObject! as RenderBox).size;
        // The name is the largest text of the card.
        final name = find
            .descendant(of: find.byWidget(card.widget), matching: find.byType(RichText))
            .evaluate()
            .map((e) => e.renderObject! as RenderParagraph)
            .reduce((a, b) => a.text.style!.fontSize! >= b.text.style!.fontSize! ? a : b);
        final inked = name.getMaxIntrinsicWidth(double.infinity);
        final tall = name.size.height / box.height, wide = inked / name.size.width;
        expect(tall > 0.55 || wide > 0.8, isTrue,
            reason: '${p.id} ${p.firstName}: «${name.text.toPlainText()}» $tall of the height, $wide of the width');
      }
    }
  });
}
