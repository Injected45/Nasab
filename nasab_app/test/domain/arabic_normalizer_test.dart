import 'package:flutter_test/flutter_test.dart';
import '../fixtures/seed_data.dart';
import 'package:nasab_app/domain/arabic_normalizer.dart';
import 'package:nasab_app/domain/genealogy.dart';

/// Must match backend/tests/Unit/ArabicNormalizerTest.php.
void main() {
  test('unifies alef variants', () {
    expect(normalizeArabic('إبراهيم'), normalizeArabic('ابراهيم'));
    expect(normalizeArabic('آدم'), 'ادم');
    expect(normalizeArabic('أحمد'), 'احمد');
  });

  test('maps taa marbuta and alef maqsura', () {
    expect(normalizeArabic('فاطمة'), 'فاطمه');
    expect(normalizeArabic('مصطفى'), 'مصطفي');
  });

  test('strips tashkeel and tatweel', () {
    expect(normalizeArabic('مُخْتَار'), 'مختار');
    expect(normalizeArabic('مـــختار'), 'مختار');
  });

  test('trims and collapses whitespace', () {
    expect(normalizeArabic('  عبد   الله \n'), 'عبد الله');
  });

  test('genealogy search matches spelling variants', () {
    final g = Genealogy(seedPersons, seedMarriages);
    expect(g.search('ابراهيم').map((p) => p.id), [8, 9]);
    // Lineage search: مختار himself, then his son and grandson by nasab.
    expect(g.search('مُخْتار').map((p) => p.id), [5, 8, 9]);
  });
}
