import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

// The app writes its digits 0-9 only, never ٠-٩ (owner, 2026-12-23): in what it
// shows, in what is typed into it, and in what it stores.

/// Converts Arabic-Indic (٠-٩) and Persian (۰-۹) digits typed on an Arabic
/// keyboard into Western digits (0-9), so the app only ever stores/shows 0-9.
class WesternDigitsFormatter extends TextInputFormatter {
  const WesternDigitsFormatter();

  static String convert(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0x0660 && r <= 0x0669) {
        b.writeCharCode(r - 0x0660 + 0x30);
      } else if (r >= 0x06F0 && r <= 0x06F9) {
        b.writeCharCode(r - 0x06F0 + 0x30);
      } else {
        b.writeCharCode(r);
      }
    }
    return b.toString();
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final t = convert(newValue.text);
    return t == newValue.text ? newValue : newValue.copyWith(text: t);
  }
}

/// Every text field of the app has it (`test/latin_digits_test.dart` checks).
const List<TextInputFormatter> kWesternDigits = [WesternDigitsFormatter()];

/// How every text field of the app draws a selection (owner, 2026-12-24:
/// «تحديد كلمة لتعديلها لا يعمل بشكل جيد … اضطر لحذف النص كاملاً»).
///
/// Flutter's default ([ui.BoxWidthStyle.max]) adds, on a right-to-left line, a
/// box from the chosen word to the end of the line: a long press on «المهدي»
/// lit half the line and put the handles away from the word, so a word could
/// hardly be chosen and changed. `test/latin_digits_test.dart` checks that
/// every field has it.
const kTightSelection = ui.BoxWidthStyle.tight;

/// Material's texts in Arabic with their dates in 0-9. Flutter brings its own
/// Arabic dates, written ٠-٩ (the date picker's days and years, for one);
/// the Arabic numbers of intl are 0-9 already.
class LatinDigitsMaterialLocalizations extends LocalizationsDelegate<MaterialLocalizations> {
  const LatinDigitsMaterialLocalizations._();

  static const LocalizationsDelegate<MaterialLocalizations> delegate = LatinDigitsMaterialLocalizations._();

  @override
  bool isSupported(Locale locale) => GlobalMaterialLocalizations.delegate.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    // Read by each date format when it first writes a date, so set before.
    intl.DateFormat.useNativeDigitsByDefaultFor(intl.Intl.canonicalizedLocale(locale.toString()), false);
    intl.DateFormat.useNativeDigitsByDefaultFor(locale.languageCode, false);
    return GlobalMaterialLocalizations.delegate.load(locale);
  }

  @override
  bool shouldReload(LatinDigitsMaterialLocalizations old) => false;
}
