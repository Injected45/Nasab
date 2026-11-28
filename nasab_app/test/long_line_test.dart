import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/state/family_store.dart';

void main() {
  testWidgets(
    'a long line of fathers: folded strip, hangs from the origin, goes back up in order',
    (tester) async {
      tester.view.physicalSize = const Size(430, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Person p(int id, String name, int? father, {String? nick}) =>
          Person(id: id, firstName: name, fatherId: father, nickname: nick);
      // حسين ← أمحمد ← علي ← الحاج عبد ← مشري ← عبدالمولى ← عبدالمولى ← {عبدالمولى، الشوبكي}
      final store = FamilyStore.memory(
        persons: [
          p(1, 'آدم', null),
          p(2, 'محمد', 1, nick: 'برعاص'),
          p(3, 'حسين', 2),
          p(4, 'مسعود', 2),
          p(5, 'أمحمد', 3),
          p(6, 'علي', 5),
          p(7, 'الحاج عبد', 6),
          p(8, 'مشري', 7),
          p(9, 'عبدالمولى', 8),
          p(10, 'عبدالمولى', 9),
          p(11, 'عبدالمولى', 10),
          p(12, 'الشوبكي', 10),
          p(13, 'محمد', 12),
          p(14, 'محمود', 12),
        ],
        marriages: const [],
        events: const [],
        selectedId: 2,
      );
      await tester.pumpWidget(NasabApp(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();

      Future<void> press(Finder f) async {
        await tester.ensureVisible(f.last);
        await tester.pumpAndSettle();
        await tester.tap(f.last, warnIfMissed: false);
        await tester.pumpAndSettle();
      }

      await press(find.byKey(const Key('banner-expand')));
      await press(find.text('حسين'));
      // down, one father at a time
      for (final n in ['أمحمد', 'علي', 'الحاج عبد', 'مشري']) {
        await press(find.text(n));
      }
      // 5 generations deep: أمحمد is now folded into the strip, مشري still drawn
      expect(find.text('مشري'), findsWidgets);
      for (final n in ['عبدالمولى']) {
        await press(find.text(n));
      }
      await press(find.text('عبدالمولى'));
      await press(find.text('الشوبكي'));
      expect(find.text('محمد'), findsWidgets);
      expect(find.text('محمود'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // back up by the strip: press «أمحمد» — his sons show again (علي only)
      await press(find.text('أمحمد').first);
      expect(find.text('الشوبكي'), findsNothing);
      expect(find.text('علي'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
