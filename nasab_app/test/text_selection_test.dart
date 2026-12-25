import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/screens/suggestions_screen.dart';

import 'fakes/fake_family_repository.dart';
import 'helpers.dart';

// Owner, 2026-12-24: «تحديد كلمة لتعديلها لا يعمل بشكل جيد … اضطر لحذف النص
// كاملاً». Flutter's default selection lit from the chosen word to the end of
// a right-to-left line, and put the handles there: every field has
// kTightSelection now (test/latin_digits_test.dart checks each).
void main() {
  setUpAll(() async {
    // The real font: the test font does not show it.
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
  });

  testWidgets('a long press chooses the word under the finger, and lights that word only', (tester) async {
    await pumpApp(tester, repo: FakeFamilyRepository()..role = 'member', role: 'member', size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const MySuggestionsScreen()));
    await tester.pumpAndSettle();

    const words = 'أقترح أن نضيف صفحة لصور المصادر القديمة، مثل شجرة العائلة المكتوبة باليد عند الحاج محمد بن عبدالله '
        'المهدي، وأن يكتب كل عضو ما يعرفه عن أجداده';
    final body = find.byKey(const Key('suggestion-body'));
    await tester.enterText(body, words);
    await tester.pumpAndSettle();
    final field = tester.renderObject<RenderEditable>(
      find.descendant(of: body, matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Editable')),
    );
    for (final w in ['الحاج', 'المهدي', 'شجرة']) {
      final at = words.indexOf(w);
      final word = TextSelection(baseOffset: at, extentOffset: at + w.length);
      final boxes = field.getBoxesForSelection(word);
      expect(boxes, hasLength(1), reason: '$w: lit as wide as the word, not to the end of its line');
      await tester.longPressAt(field.localToGlobal(boxes.single.toRect().center));
      await tester.pumpAndSettle();
      final chosen = tester.widget<TextField>(body).controller!.selection;
      expect(chosen.textInside(words), w);
      // Tap away: the next long press starts afresh.
      await tester.tapAt(field.localToGlobal(boxes.single.toRect().centerLeft));
      await tester.pumpAndSettle();
    }
  });
}
