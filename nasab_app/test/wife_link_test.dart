import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  test('a linked wife shows her husband\'s children once, with no second copy', () {
    Person p(int id, String name, int? father, {Gender g = Gender.male, int? marriage}) =>
        Person(id: id, firstName: name, fatherId: father, gender: g, marriageId: marriage);
    final g = Genealogy(
      [
        p(1, 'الجد', null),
        p(2, 'الأب', 1),
        p(3, 'مريم', 1, g: Gender.female), // a daughter of the family, wife of 5
        p(5, 'الزوج', 1),
        p(6, 'ابن مريم', 5, marriage: 50),
        p(7, 'بنت مريم', 5, g: Gender.female, marriage: 50),
      ],
      const [
        Marriage(id: 50, husbandId: 5, wifeName: 'مريم بنت الجد', originType: Marriage.insideLabel, wifeId: 3),
      ],
    );
    // under the husband: his batn
    expect(g.childrenOfMarriage(g.marriageById(50)!).map((c) => c.id), [6, 7]);
    // on HER page the same children come through the link, each once, sons first
    expect(g.kidsOf(g.byId(3)!).map((c) => c.id), [6, 7]);
    expect(g.marriagesOfWife(3).single.husbandId, 5);
  });
}
