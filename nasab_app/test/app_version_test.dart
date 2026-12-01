import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';

void main() {
  testWidgets('the admin screen shows the app version at the bottom', (tester) async {
    await pumpApp(tester, size: const Size(430, 2200));
    await tester.tap(find.text('الإدارة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('app-version')));
    // Tests are not a distributed build, so there is no version name.
    expect(find.text('نسخة التطوير'), findsOneWidget);
  });
}
