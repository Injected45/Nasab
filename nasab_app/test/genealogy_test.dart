import 'package:flutter_test/flutter_test.dart';
import 'fixtures/sample_data.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  final g = Genealogy(samplePersons, sampleMarriages);

  test('ancestorsOf walks to the root, self first', () {
    expect(g.ancestorsOf(7).map((p) => p.id), [7, 6, 4, 3, 2, 1]);
    expect(g.ancestorsOf(999), isEmpty);
  });

  test('ancestorsOf terminates on cyclic data', () {
    final cyclic = Genealogy(const [
      Person(id: 1, firstName: 'أ', fatherId: 2),
      Person(id: 2, firstName: 'ب', fatherId: 1),
    ], const []);
    expect(cyclic.ancestorsOf(1).map((p) => p.id), [1, 2]);
    expect(cyclic.generationDepth(1), 1);
  });

  test('childrenByBatn groups by marriage and sorts by birth year', () {
    final groups = g.childrenByBatn(3);
    expect(groups.length, 2);
    expect(groups[0].marriage?.id, 101);
    expect(groups[0].children.map((p) => p.id), [4, 10]);
    expect(groups[1].marriage?.id, 102);
    expect(groups[1].children.map((p) => p.id), [5]);
    expect(groups[0].title, contains('البطن الأول'));
  });

  test('children without a known marriage are unclassified', () {
    final g2 = Genealogy(const [
      Person(id: 1, firstName: 'أب'),
      Person(id: 2, firstName: 'ابن', fatherId: 1),
    ], const []);
    expect(g2.childrenByBatn(1).single.title, 'ذرية غير مصنفة ببطن');
  });

  test('isUnder', () {
    expect(g.isUnder(7, 4), isTrue);
    expect(g.isUnder(4, 4), isTrue);
    expect(g.isUnder(9, 4), isFalse);
  });

  test('kinship finds closest common ancestor and Arabic relation', () {
    final k = g.kinship(7, 9)!;
    expect(k.common.id, 3);
    expect(k.stepsA, 3);
    expect(k.stepsB, 3);

    expect(g.kinship(6, 7)!.relationAr, 'أب');
    expect(g.kinship(7, 6)!.relationAr, 'ابن');
    expect(g.kinship(4, 7)!.relationAr, 'جد (أبو الأب)');
    expect(g.kinship(4, 5)!.relationAr, 'أخ لأب'); // different batns
    expect(g.kinship(5, 6)!.relationAr, 'عم');
    expect(g.kinship(6, 8)!.relationAr, 'ابن عم');
    expect(g.kinship(7, 7)!.relationAr, 'نفس الشخص');
    expect(g.kinship(7, 9)!.relationAr, 'ابن ابن عم الأب');
  });

  test('kinship returns null when unrelated', () {
    final g2 = Genealogy(const [
      Person(id: 1, firstName: 'أ'),
      Person(id: 2, firstName: 'ب'),
    ], const []);
    expect(g2.kinship(1, 2), isNull);
  });

  test('search matches name, nickname and place', () {
    expect(g.search('طرابلس').map((p) => p.id), [8, 9]);
    expect(g.search('شيخ').map((p) => p.id), [5]);
    expect(g.search('  '), isEmpty);
  });

  test('locations counts current places', () {
    final loc = g.locations();
    expect(loc['طرابلس'], 2);
    expect(loc['البيضاء'], 4);
  });

  test('generationDepth', () {
    expect(g.generationDepth(1), 0);
    expect(g.generationDepth(7), 5);
    expect(g.maxDepth, 5);
  });
}
