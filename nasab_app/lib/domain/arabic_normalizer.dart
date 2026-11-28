/// Normalizes Arabic text for search so common spelling variants match.
/// Must stay identical to backend/app/Support/ArabicNormalizer.php.
String normalizeArabic(String? text) {
  if (text == null) return '';
  var s = text
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');
  // Tashkeel U+064B–U+0652, superscript alef U+0670, tatweel U+0640.
  s = s.replaceAll(RegExp('[ً-ْٰـ]'), '');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}
