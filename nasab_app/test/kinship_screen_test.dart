import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/data/bundled_data.dart';
import 'package:nasab_app/state/family_store.dart';

void main() {
  testWidgets('the kinship screen on the real tree: Bar\'as and the Prophet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = BundledData.parse(
      File('data/prophet_family.json').readAsStringSync(),
    );
    final store = FamilyStore.memory(
      persons: b.persons,
      marriages: b.marriages,
      events: b.events,
      selectedId: b.selectedId,
    );
    await tester.pumpWidget(NasabApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('القرابة'));
    await tester.pumpAndSettle();

    // starts from the selected person (Bar'as) and the Prophet ﷺ
    expect(
      find.textContaining(
        'من الذرية (الجيل 31) عن طريق ابنته فاطمة',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('الأصل'), findsOneWidget);
    expect(find.textContaining('تمرّ هذه الصلة عبر: فاطمة'), findsOneWidget);
    // each field names the fathers, so two people of one name are never confused
    expect(find.textContaining('بن فخر الدين بن يحيى'), findsWidgets);

    // the second tie (through Abu Talib, the Prophet's uncle) is folded underneath
    await tester.ensureVisible(find.textContaining('صلات أخرى بينهما'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('صلات أخرى بينهما'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('من ذرية عم — أبو طالب', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('أقرب جد مشترك'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
