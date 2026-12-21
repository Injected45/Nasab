import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  testWidgets(
    'banners: the number opens the branches, anywhere else goes one level up',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Person p(int id, String name, int? father, {String? nick}) =>
          Person(id: id, firstName: name, fatherId: father, nickname: nick);
      // a long chain so the page scrolls; the Prophet sits in the middle, Bar'as at the end
      final persons = <Person>[p(1, 'آدم', null)];
      for (var i = 2; i <= 14; i++) {
        persons.add(p(i, 'جد$i', i - 1));
      }
      persons
        ..add(p(20, 'عبدالمطلب', 14))
        ..add(p(21, 'عبدالله', 20))
        ..add(p(22, 'محمد', 21)) // the Prophet
        ..add(p(23, 'فاطمة', 22))
        ..add(p(24, 'ابن1', 23))
        ..add(p(25, 'ابن2', 24))
        ..add(p(26, 'ابن3', 25))
        ..add(p(27, 'ابن4', 26))
        ..add(p(28, 'محمد', 27, nick: 'برعاص'))
        ..add(p(29, 'حسين', 28))
        ..add(p(30, 'مسعود', 28));
      final store = memoryStore(
        persons: persons,
        marriages: const [],
        events: const [],
        selectedId: 28,
      );
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();

      final scroll = find.byType(Scrollable).first;
      double offset() => tester.state<ScrollableState>(scroll).position.pixels;

      // Bar'as banner: bring it into view
      await tester.ensureVisible(find.textContaining('الملقب برعاص').last);
      await tester.pumpAndSettle();
      final atBaras = offset();
      expect(atBaras, greaterThan(100)); // the page did scroll down to him

      // tapping the banner itself (not the number) goes up to the Prophet's banner
      // (the chain opens AT برعاص: his ancestors are folded until then)
      expect(find.textContaining('صعود: أجداد'), findsOneWidget);
      await tester.tap(find.textContaining('الملقب برعاص').last);
      await tester.pumpAndSettle();
      expect(find.text('حسين'), findsNothing); // it did not open its branches
      expect(find.textContaining('طي ما فوق'), findsOneWidget); // the ancestors unfolded
      expect(tester.getTopLeft(find.text('محمد ﷺ').last).dy, inInclusiveRange(0, 900));

      // the number opens the branches
      await tester.ensureVisible(find.byKey(const Key('banner-expand')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('banner-expand')).last);
      await tester.pumpAndSettle();
      expect(find.text('حسين'), findsOneWidget);

      // tapping the Prophet's banner goes back to the top of the page
      await tester.ensureVisible(find.text('محمد ﷺ').last);
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(0));
      await tester.tap(find.text('محمد ﷺ').last, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(offset(), 0);
      expect(tester.takeException(), isNull);
    },
  );
}
