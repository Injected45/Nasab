/// One form for every phone of an account, the twin of
/// backend/app/Support/Phone.php: +218 and nine digits for Libya (written 09…,
/// 9…, 2189…, 002189… or with Arabic digits), or + and the international
/// number. Null when it is no phone.
String? normalizePhone(String? raw) {
  if (raw == null) return null;
  const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in raw.split('')) {
    final a = arabic.indexOf(ch), p = persian.indexOf(ch);
    b.write(a >= 0 ? '$a' : p >= 0 ? '$p' : ch);
  }
  var s = b.toString().replaceAll(RegExp('[\\s\\-().\u200E\u200F\u202A-\u202E]'), '');
  if (s.startsWith('00')) s = '+${s.substring(2)}';
  if (s.startsWith('+')) {
    final digits = s.substring(1);
    if (!RegExp(r'^[0-9]{8,15}$').hasMatch(digits)) return null;
    if (digits.startsWith('218')) return RegExp(r'^2189[0-9]{8}$').hasMatch(digits) ? '+$digits' : null;
    return '+$digits';
  }
  if (RegExp(r'^2189[0-9]{8}$').hasMatch(s)) return '+$s';
  if (RegExp(r'^09[0-9]{8}$').hasMatch(s)) return '+218${s.substring(1)}';
  if (RegExp(r'^9[0-9]{8}$').hasMatch(s)) return '+218$s';
  return null;
}

/// How a Libyan number is written at home: 0925550123.
String localPhone(String phone) => phone.startsWith('+218') ? '0${phone.substring(4)}' : phone;
