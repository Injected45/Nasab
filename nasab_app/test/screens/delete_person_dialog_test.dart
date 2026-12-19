import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

/// One tap once deleted 328 names on the live tree (2026-12-19).
void main() {
  FilledButton button(WidgetTester tester) => tester.widget(find.widgetWithText(FilledButton, 'حذف'));

  testWidgets('a name with people under it goes only after their number is typed', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = FakeFamilyRepository();
    final store = await pumpApp(tester, role: 'super_admin', repo: repo);
    final context = tester.element(find.byType(Scaffold).first);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PersonDetailScreen(personId: 5)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('حذف الاسم'));
    await tester.pumpAndSettle();

    final count = find.byKey(const Key('delete-count'));
    expect(find.text('للتأكيد اكتب عدد الأسماء التي ستُحذف: 3'), findsOneWidget);
    expect(button(tester).onPressed, isNull, reason: 'nothing typed yet');
    for (final wrong in ['2', '33', 'نعم']) {
      await tester.enterText(count, wrong);
      await tester.pump();
      expect(button(tester).onPressed, isNull, reason: wrong);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(store.genealogy.byId(5), isNotNull);

    for (final right in ['3', '٣', '۳']) {
      await tester.enterText(count, right);
      await tester.pump();
      expect(button(tester).onPressed, isNotNull, reason: right);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect([5, 8, 9].map(store.genealogy.byId), everyElement(isNull));
    expect(repo.persons.keys, isNot(contains(5)));
  });
}
