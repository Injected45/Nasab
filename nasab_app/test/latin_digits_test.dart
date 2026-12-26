import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/chat_widgets.dart';

import 'helpers.dart';

// Owner, 2026-12-23: «اجعل الارقام بالانجليزيه فقط … في كل المحاكي والتطبيق».
// The app writes its digits 0-9, never ٠-٩ (nor the Persian ۰-۹).
final _hindi = RegExp('[\u0660-\u0669\u06F0-\u06F9]');

/// The files that turn ٠-٩ and ۰-۹ into 0-9, and so have to name them.
const _converters = {'domain/phone.dart', 'widgets/delete_person_dialog.dart', 'widgets/digits.dart'};

Iterable<File> _sources() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

String _name(File f) => f.path.replaceAll(r'\', '/').replaceFirst(RegExp('^lib/'), '');

void main() {
  test('no text of the app is written in ٠-٩', () {
    final found = <String>[];
    for (final f in _sources()) {
      if (_converters.contains(_name(f))) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (_hindi.hasMatch(lines[i])) found.add('${_name(f)}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(found, isEmpty);
    expect(chatCount(150), '99+');
  });

  // An Arabic keyboard types ٠-٩: each field turns them into 0-9 as they are
  // typed, so they are neither shown nor stored so.
  test('every text field turns the digits typed into it into 0-9', () {
    final field = RegExp(r'(?<![\w.])(TextField|TextFormField)\(');
    final missing = <String>[];
    for (final f in _sources()) {
      final text = f.readAsStringSync();
      for (final m in field.allMatches(text)) {
        var depth = 1, i = m.end;
        while (depth > 0 && i < text.length) {
          final c = text[i++];
          if (c == '(') depth++;
          if (c == ')') depth--;
        }
        if (!text.substring(m.start, i).contains('kWesternDigits')) {
          missing.add('${_name(f)}:${'\n'.allMatches(text.substring(0, m.start)).length + 1}');
        }
      }
    }
    expect(missing, isEmpty);
  });

  // Owner, 2026-12-24: a word could hardly be chosen and changed. Flutter's
  // default selection lit from the word to the end of a right-to-left line.
  test('every text field selects a word as wide as the word', () {
    final field = RegExp(r'(?<![\w.])(TextField|TextFormField)\(');
    final missing = <String>[];
    var fields = 0;
    for (final f in _sources()) {
      final text = f.readAsStringSync();
      for (final m in field.allMatches(text)) {
        var depth = 1, i = m.end;
        while (depth > 0 && i < text.length) {
          final c = text[i++];
          if (c == '(') depth++;
          if (c == ')') depth--;
        }
        fields++;
        if (!text.substring(m.start, i).contains('selectionWidthStyle: kTightSelection')) {
          missing.add('${_name(f)}:${'\n'.allMatches(text.substring(0, m.start)).length + 1}');
        }
      }
    }
    expect(fields, greaterThan(30));
    expect(missing, isEmpty);
  });

  // Owner, 2026-12-26: the menu with «تحديد الكل» everywhere, and no field that
  // selects all of its text by itself when entered (the web did).
  test('every text field has the menu of the app', () {
    final missing = <String>[];
    for (final f in _sources()) {
      final text = f.readAsStringSync();
      final fields = RegExp(r'(?<![\w.])(TextField|TextFormField)\(').allMatches(text).length;
      final readable = RegExp(r'(?<![\w.])SelectableText\(').allMatches(text).length;
      if ('contextMenuBuilder: editMenu'.allMatches(text).length != fields + readable || 'selectAllOnFocus: false'.allMatches(text).length != fields) {
        missing.add(_name(f));
      }
    }
    expect(missing, isEmpty);
  });

  // Flutter's own Arabic dates are written ٠-٩: the app loads Material's texts
  // with its dates in 0-9.
  testWidgets('the dates of the date picker are written 0-9', (tester) async {
    await pumpApp(tester);
    final context = tester.element(find.byType(Scaffold).first);
    final words = MaterialLocalizations.of(context);
    expect(words.formatMediumDate(DateTime(2026, 12, 23)), contains('23'));
    expect(words.formatYear(DateTime(1978)), '1978');
    expect(words.formatCompactDate(DateTime(2026, 12, 23)), isNot(matches(_hindi)));

    showDatePicker(
      context: context,
      initialDate: DateTime(2026, 12, 23),
      firstDate: DateTime(1900),
      lastDate: DateTime(2030),
    );
    await tester.pumpAndSettle();
    expect(find.text('23'), findsOneWidget);
    final shown = [
      for (final t in tester.widgetList<RichText>(find.byType(RichText))) t.text.toPlainText(),
    ].where(_hindi.hasMatch);
    expect(shown, isEmpty);
  });
}
