import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/widgets/digits.dart';
import 'package:nasab_app/widgets/text_editing.dart';

// Owner, 2026-12-26: on his iPhone a text could not be selected, nor the cursor
// put on a letter; «نفس ما يتم في محادثات واتساب».
void main() {
  const words = 'مبروكة طاهر عيسى عبدالله';
  late TextEditingController text;
  String? clipboard;

  setUpAll(() async {
    await (FontLoader('Amiri')..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))).load();
  });

  Future<RenderEditable> open(WidgetTester tester, {String value = words, int lines = 1, bool readOnly = false}) async {
    text = TextEditingController(text: value);
    addTearDown(text.dispose);
    clipboard = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      if (call.method == 'Clipboard.getData') return {'text': clipboard ?? ''};
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Amiri'),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        LatinDigitsMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (_, child) => TouchTextEditing(child: child!),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: TextField(
              controller: text,
              maxLines: lines,
              readOnly: readOnly,
              selectionWidthStyle: kTightSelection,
              contextMenuBuilder: editMenu,
              selectAllOnFocus: false,
              style: const TextStyle(fontSize: 20, fontFamily: 'Amiri'),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(onPressed: text.clear, icon: const Icon(Icons.clear)),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
  }

  /// Where the cursor stands before the letter [offset].
  Offset at(RenderEditable f, int offset) =>
      f.localToGlobal(f.getLocalRectForCaret(TextPosition(offset: offset)).center);
  Offset middle(RenderEditable f, String word) {
    final i = text.text.indexOf(word);
    return f.localToGlobal(
      f.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + word.length)).single.toRect().center,
    );
  }

  String chosen() => text.selection.textInside(text.text);
  Future<void> settle(WidgetTester tester) => tester.pump(const Duration(milliseconds: 600));

  final phone = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('a tap puts the cursor on any letter, and what is typed goes there', (tester) async {
    final f = await open(tester);
    for (var i = 0; i <= words.length; i++) {
      await tester.tapAt(at(f, i));
      await settle(tester);
      expect(text.selection, isA<TextSelection>().having((s) => s.isCollapsed, 'collapsed', isTrue));
      // Between two letters whose shapes overlap, either side of the line is right.
      expect((at(f, text.selection.baseOffset) - at(f, i)).distance, lessThan(3), reason: 'letter $i');
    }
    await tester.tapAt(at(f, 2));
    await settle(tester);
    expect(text.selection.baseOffset, 2);
    final v = text.value;
    tester.testTextInput.updateEditingValue(v.replaced(const TextRange(start: 2, end: 3), 'X'));
    await tester.pump();
    expect(text.text, 'مبX${words.substring(3)}');
  }, variant: phone);

  testWidgets('holding selects the word, in a field in use or not; moving on selects more', (tester) async {
    final f = await open(tester);
    for (var round = 0; round < 2; round++) {
      await tester.longPressAt(middle(f, 'طاهر'));
      await settle(tester);
      expect(chosen(), 'طاهر');
      expect(f.floatingCursorOn, isFalse, reason: 'no grey cursor');
      for (final b in ['قص', 'نسخ', 'لصق', 'تحديد الكل']) {
        expect(find.text(b), findsOneWidget, reason: b);
      }
      await tester.tapAt(at(f, 1));
      await settle(tester);
      expect(find.text('نسخ'), findsNothing);
    }
    final g = await tester.startGesture(middle(f, 'طاهر'));
    await tester.pump(const Duration(milliseconds: 450));
    await g.moveTo(middle(f, 'عيسى'));
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(chosen(), 'طاهر عيسى');
  }, variant: phone);

  testWidgets('«تحديد الكل» then «نسخ»; «لصق» over what is selected', (tester) async {
    final f = await open(tester);
    await tester.longPressAt(middle(f, 'عيسى'));
    await settle(tester);
    await tester.tap(find.text('تحديد الكل'));
    await settle(tester);
    expect(chosen(), words);
    expect(find.text('تحديد الكل'), findsNothing, reason: 'all is selected');
    await tester.tap(find.text('نسخ'));
    await settle(tester);
    expect(clipboard, words);
    clipboard = 'سالم';
    await tester.longPressAt(middle(f, 'طاهر'));
    await settle(tester);
    await tester.tap(find.text('لصق'));
    await settle(tester);
    expect(text.text, 'مبروكة سالم عيسى عبدالله');
  }, variant: phone);

  testWidgets('a tap on the cursor opens the menu, and a second one closes it', (tester) async {
    final f = await open(tester);
    await tester.tapAt(at(f, 9));
    await settle(tester);
    expect(find.text('لصق'), findsNothing);
    await tester.tapAt(at(f, 9));
    await settle(tester);
    expect(find.text('لصق'), findsOneWidget);
    await tester.tapAt(at(f, 9));
    await settle(tester);
    expect(find.text('لصق'), findsNothing);
    await tester.tapAt(at(f, 9));
    await settle(tester);
    await tester.tap(find.text('تحديد'));
    await settle(tester);
    expect(chosen(), 'طاهر');
    expect(find.text('نسخ'), findsOneWidget);
  }, variant: phone);

  testWidgets('an end of what is selected moves letter by letter, held or dragged at once', (tester) async {
    final f = await open(tester);
    for (final hold in [true, false]) {
      await tester.tapAt(at(f, 0));
      await settle(tester);
      await tester.longPressAt(middle(f, 'طاهر'));
      await settle(tester);
      final end = words.indexOf('طاهر') + 4;
      final g = await tester.startGesture(at(f, end));
      if (hold) await tester.pump(const Duration(milliseconds: 450));
      final to = at(f, end + 3) - at(f, end);
      for (var i = 1; i <= 10; i++) {
        await g.moveBy(to / 10);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(tester);
      expect(chosen(), 'طاهر عي', reason: 'held: $hold');
      expect(find.text('نسخ'), findsOneWidget);
    }
  }, variant: phone);

  testWidgets('the menu answers over the end of what is selected, with a finger that moves a little', (tester) async {
    final f = await open(tester);
    await tester.longPressAt(middle(f, 'طاهر'));
    await settle(tester);
    final button = tester.getRect(find.text('نسخ'));
    final g = await tester.startGesture(button.bottomCenter - const Offset(0, 1));
    await g.moveBy(const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await g.up();
    await settle(tester);
    expect(clipboard, 'طاهر');
  }, variant: phone);

  testWidgets('two taps select the word', (tester) async {
    final f = await open(tester);
    await tester.tapAt(middle(f, 'عيسى'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(middle(f, 'عيسى'));
    await settle(tester);
    expect(chosen(), 'عيسى');
    expect(find.text('نسخ'), findsOneWidget);
  }, variant: phone);

  testWidgets('an empty field held offers «لصق» alone; the button of a field is not a tap on its text', (tester) async {
    var f = await open(tester, value: '');
    await tester.longPressAt(f.localToGlobal(f.size.center(Offset.zero)));
    await settle(tester);
    expect(find.text('لصق'), findsOneWidget);
    expect(find.text('تحديد الكل'), findsNothing);
    f = await open(tester);
    await tester.tap(find.byIcon(Icons.clear));
    await settle(tester);
    expect(text.text, isEmpty);
  }, variant: phone);

  testWidgets('a text only read is selected and copied, and has no «لصق»', (tester) async {
    final f = await open(tester, readOnly: true);
    await tester.longPressAt(middle(f, 'طاهر'));
    await settle(tester);
    expect(chosen(), 'طاهر');
    expect(find.text('لصق'), findsNothing);
    expect(find.text('تحديد الكل'), findsOneWidget);
  }, variant: phone);

  testWidgets('a text of several lines: the letter of each line', (tester) async {
    final f = await open(tester, value: '$words\n$words\n$words', lines: 4);
    for (final i in [2, 30, 58]) {
      await tester.tapAt(at(f, i));
      await settle(tester);
      expect(text.selection.baseOffset, i);
    }
  }, variant: phone);

  testWidgets('Android keeps its own way, with the same menu', (tester) async {
    final f = await open(tester);
    await tester.tapAt(at(f, 9));
    await settle(tester);
    expect(text.selection.baseOffset, 9);
    await tester.longPressAt(middle(f, 'عيسى'));
    await settle(tester);
    expect(chosen(), 'عيسى');
    expect(find.text('تحديد الكل'), findsOneWidget);
    await tester.tap(find.text('تحديد الكل'));
    await settle(tester);
    expect(chosen(), words);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
