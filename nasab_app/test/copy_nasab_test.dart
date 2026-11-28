import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/state/family_store.dart';

import 'fixtures/sample_data.dart';

void main() {
  testWidgets(
    'the chain can be copied as a nasab line and as a numbered list',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      String? clip;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clip = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        NasabApp(
          store: FamilyStore.memory(
            persons: samplePersons,
            marriages: sampleMarriages,
            events: sampleEvents,
            selectedId: 7,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('نسخ النسب'));
      await tester.pumpAndSettle();
      expect(clip, startsWith('المهدي'));
      expect(clip, contains(' بن عبدالله بن سالم بن برعاص '));
      expect(clip, endsWith('آدم'));
      expect(find.text('تم نسخ النسب'), findsOneWidget);

      await tester.tap(find.text('نسخ مرقّمًا'));
      await tester.pumpAndSettle();
      expect(clip, startsWith('1- آدم'));
      expect(clip, contains('\n'));
      expect(clip, contains('- المهدي'));
    },
  );
}
