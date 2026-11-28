import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

/// A small family built so that every kind of relation appears once.
///
///  الأعلى(100) ← الجد(1) + الجدة(20)  [زواج 1]
///     ├─ الأب(2) + الزوجة(21 ← أبوها 25)         [زواج 2] → ابن(6) ، بنت(7)
///     │          + الزوجة2(22)                    [زواج 3] → أخ لأب(8)
///     ├─ العم(3) + (23)                           [زواج 4] → ابن عم(9) ، بنت عم(10)
///     └─ العمة(4) + زوج(24)                       [زواج 5] → ابن عمة(11) ، بنت عمة(12)
///  الجد لأم(25): ابنته الزوجة(21) ، الخال(26) + (28) [زواج 6] → ابن خال(13) ،
///                الخالة(27) + (29)                 [زواج 7] → بنت خالة(14)
///  ابن(6) → ابنه(15) ؛ بنت(7) + (30) [زواج 8] → ابنها(16)
///  ابن عم(9) + بنت عمة(12) [زواج 9] → 40
void main() {
  Person man(int id, String name, {int? father, int? marriage}) =>
      Person(id: id, firstName: name, fatherId: father, marriageId: marriage);
  Person woman(int id, String name, {int? father, int? marriage}) => Person(
    id: id,
    firstName: name,
    gender: Gender.female,
    fatherId: father,
    marriageId: marriage,
  );

  final persons = [
    man(100, 'الأعلى'),
    man(1, 'الجد', father: 100),
    woman(20, 'الجدة'),
    man(2, 'الأب', father: 1, marriage: 1),
    man(3, 'العم', father: 1, marriage: 1),
    woman(4, 'العمة', father: 1, marriage: 1),
    man(25, 'الجد لأم'),
    woman(21, 'الزوجة', father: 25),
    woman(22, 'الزوجة2'),
    man(26, 'الخال', father: 25),
    woman(27, 'الخالة', father: 25),
    man(23, 'ز3'),
    man(24, 'زوج العمة'),
    man(29, 'ز5'),
    man(30, 'زوج البنت'),
    man(6, 'الابن', father: 2, marriage: 2),
    woman(7, 'البنت', father: 2, marriage: 2),
    man(8, 'الأخ لأب', father: 2, marriage: 3),
    man(9, 'ابن العم', father: 3, marriage: 4),
    woman(10, 'بنت العم', father: 3, marriage: 4),
    man(11, 'ابن العمة', father: 24, marriage: 5),
    woman(12, 'بنت العمة', father: 24, marriage: 5),
    man(13, 'ابن الخال', father: 26, marriage: 6),
    woman(14, 'بنت الخالة', father: 29, marriage: 7),
    man(15, 'حفيد', father: 6),
    man(16, 'سبط', father: 30, marriage: 8),
    man(40, 'ولد مشترك', father: 9, marriage: 9),
    man(41, 'شقيقه', father: 9, marriage: 9),
    // entered under his mother alone: no father in the tree
    const Person(id: 50, firstName: 'ولد أمه', motherId: 7),
  ];
  final marriages = [
    const Marriage(
      id: 1,
      husbandId: 1,
      wifeName: 'الجدة',
      originType: 'x',
      wifeId: 20,
    ),
    const Marriage(
      id: 2,
      husbandId: 2,
      wifeName: 'الزوجة',
      originType: 'x',
      wifeId: 21,
    ),
    const Marriage(
      id: 3,
      husbandId: 2,
      wifeName: 'الزوجة2',
      originType: 'x',
      wifeId: 22,
    ),
    const Marriage(id: 4, husbandId: 3, wifeName: 'ز3', originType: 'x'),
    const Marriage(
      id: 5,
      husbandId: 24,
      wifeName: 'العمة',
      originType: 'x',
      wifeId: 4,
    ),
    const Marriage(id: 6, husbandId: 26, wifeName: 'ز', originType: 'x'),
    const Marriage(
      id: 7,
      husbandId: 29,
      wifeName: 'الخالة',
      originType: 'x',
      wifeId: 27,
    ),
    const Marriage(
      id: 8,
      husbandId: 30,
      wifeName: 'البنت',
      originType: 'x',
      wifeId: 7,
    ),
    const Marriage(
      id: 9,
      husbandId: 9,
      wifeName: 'بنت العمة',
      originType: 'x',
      wifeId: 12,
    ),
  ];
  final all = [...persons];
  final g = Genealogy(all, marriages);

  String rel(int a, int b) {
    final r = g.kinshipReport(a, b);
    expect(r.relations, isNotEmpty, reason: '$a ← $b');
    return r.closest!.term;
  }

  group('direct line', () {
    test('parents and grandparents, by father and by mother', () {
      expect(rel(2, 6), 'أب');
      expect(rel(21, 6), 'أم');
      expect(rel(1, 6), 'جد (أبو الأب)');
      expect(rel(20, 6), 'جدة (أم الأب)');
      expect(rel(25, 6), 'جد (أبو الأم)');
      expect(rel(100, 6), 'جد (أبو أبي أبيه)');
    });

    test('children and grandchildren, by a son and by a daughter', () {
      expect(rel(6, 2), 'ابن');
      expect(rel(7, 2), 'بنت');
      expect(rel(15, 2), 'حفيد (ابن ابنه)');
      expect(rel(16, 2), 'سبط (ابن ابنته)');
    });

    test('far ancestors are described, not guessed', () {
      // 40 → 9 → 3 → 1 → 100
      expect(
        g.kinshipReport(100, 40).relations.map((e) => e.term),
        contains('جد (أبو أبي أبي أبيه)'),
      );
      final r = g.kinshipReport(40, 100).closest!;
      expect(r.term, 'من الذرية (الجيل 4) عن طريق ابنه الجد');
    });
  });

  group('brothers and sisters', () {
    test('full, and by the father only', () {
      expect(rel(6, 7), 'أخ شقيق');
      expect(rel(7, 6), 'أخت شقيقة');
      expect(rel(8, 6), 'أخ لأب');
      expect(rel(6, 8), 'أخ لأب');
    });
  });

  group('uncles and aunts, paternal and maternal', () {
    test('uncle / aunt', () {
      expect(rel(3, 6), 'عم');
      expect(rel(4, 6), 'عمة');
      expect(rel(26, 6), 'خال');
      expect(rel(27, 6), 'خالة');
      expect(rel(3, 15), 'عم الأب');
      expect(rel(4, 15), 'عمة الأب');
      expect(rel(26, 15), 'خال الأب');
    });

    test('nephews and nieces', () {
      expect(rel(6, 3), 'ابن أخ');
      expect(rel(7, 3), 'بنت أخ');
      expect(rel(16, 6), 'ابن أخت');
      expect(rel(15, 3), 'ابن ابن أخ');
    });
  });

  group('cousins, of every kind', () {
    test('by a paternal uncle or aunt, and by a maternal uncle or aunt', () {
      expect(rel(9, 6), 'ابن عم');
      expect(rel(10, 6), 'بنت عم');
      expect(rel(11, 6), 'ابن عمة');
      expect(rel(12, 6), 'بنت عمة');
      expect(rel(13, 6), 'ابن خال');
      expect(rel(14, 6), 'بنت خالة');
      expect(rel(9, 15), 'ابن عم الأب');
    });
  });

  group('a child recorded under his mother only', () {
    test('she is his mother, never his father', () {
      expect(rel(7, 50), 'أم');
      expect(rel(50, 7), 'ابن');
      expect(rel(2, 50), 'جد (أبو الأم)');
      expect(rel(50, 6), 'ابن أخت');
      expect(rel(6, 50), 'خال');
      expect(rel(16, 50), 'أخ (من جهة الأم)');
    });

    test('his nasab continues through her', () {
      expect(g.nasabOf(50, limit: 4), 'ولد أمه بن البنت بنت الأب بن الجد');
      expect(g.kidsOf(g.byId(7)!).map((p) => p.id), containsAll([16, 50]));
    });
  });

  group('more than one relationship', () {
    test('a man whose parents are cousins is related through both', () {
      final r = g.kinshipReport(40, 2);
      final terms = r.relations.map((e) => e.term).toList();
      expect(terms, contains('ابن ابن أخ'));
      expect(terms, contains('ابن بنت أخت'));
      expect(r.relations.every((e) => e.common.id == 1), isTrue);
      // the route through the mother names the woman it passes through
      final viaMother = r.relations.firstWhere((e) => e.term == 'ابن بنت أخت');
      expect(viaMother.viaWomen.map((w) => w.id), [12, 4]);
    });

    test('full brothers whose parents are cousins are brothers, once', () {
      // their father and mother are related, but that tie is the parents' own
      final r = g.kinshipReport(40, 41);
      expect(r.relations.map((e) => e.term), ['أخ شقيق']);
      expect(r.closest!.common.id, 9);
      expect(r.closest!.spouse!.id, 12);
    });

    test('closest relationship is listed first', () {
      final r = g.kinshipReport(40, 9);
      expect(r.closest!.term, 'ابن');
    });
  });

  group('husband and wife', () {
    test('marriage is said first, then the tie of blood', () {
      // ابن العم (9) married بنت العمة (12): his father is her mother's brother
      expect(g.kinshipReport(9, 12).relations.map((e) => e.term), [
        'زوج',
        'ابن خال',
      ]);
      expect(g.kinshipReport(12, 9).relations.map((e) => e.term), [
        'زوجة',
        'بنت عمة',
      ]);
      expect(g.kinshipReport(9, 12).closest!.marriage, isTrue);
      // the older single-answer call keeps to blood
      expect(g.kinship(9, 12)!.relationAr, 'ابن خال');
    });

    test('a couple with no shared ancestor are husband and wife only', () {
      // الأب (2) and الزوجة (21)
      expect(g.kinshipReport(2, 21).relations.map((e) => e.term), ['زوج']);
      expect(g.kinship(2, 21), isNull);
    });
  });

  group('edges', () {
    test('same person', () {
      expect(g.kinshipReport(6, 6).closest!.term, 'نفس الشخص');
    });

    test('unrelated people have no relationship', () {
      final g2 = Genealogy(const [
        Person(id: 1, firstName: 'أ'),
        Person(id: 2, firstName: 'ب'),
      ], const []);
      expect(g2.kinshipReport(1, 2).relations, isEmpty);
      expect(g2.kinship(1, 2), isNull);
    });

    test('the two directions always describe the same routes', () {
      String routes(int a, int b, {bool swap = false}) {
        final list = [
          for (final r in g.kinshipReport(a, b).relations)
            swap
                ? '${r.common.id}:${r.stepsB}:${r.stepsA}'
                : '${r.common.id}:${r.stepsA}:${r.stepsB}',
        ]..sort();
        return list.join(',');
      }

      for (final a in all) {
        for (final b in all) {
          if (a.id == b.id) continue;
          expect(
            routes(a.id, b.id),
            routes(b.id, a.id, swap: true),
            reason: '${a.id}/${b.id}',
          );
        }
      }
    });
  });
}
