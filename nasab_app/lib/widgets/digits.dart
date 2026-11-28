import 'package:flutter/services.dart';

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

const List<TextInputFormatter> kWesternDigits = [WesternDigitsFormatter()];
