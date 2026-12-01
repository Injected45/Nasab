import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/person_chart.dart';

void main() {
  test('the mother line is short: her name and her father\'s only', () {
    Person p(int id, String name, int? father, {Gender g = Gender.male, int? marriage}) =>
        Person(id: id, firstName: name, fatherId: father, gender: g, marriageId: marriage);
    final g = Genealogy(
      [
        p(1, 'عبدالرسول', null),
        p(2, 'مرزوقة', 1, g: Gender.female),
        p(3, 'الزوج', null),
        p(4, 'ابن', 3, marriage: 9),
        p(5, 'بنت', 3, g: Gender.female, marriage: 9),
      ],
      const [
        Marriage(
          id: 9,
          husbandId: 3,
          wifeName: 'مرزوقة بنت عبدالرسول محمود المبروك محمود الشوبكي',
          originType: Marriage.insideLabel,
          wifeId: 2,
        ),
      ],
    );
    expect(kinLine(g, g.byId(4)!), 'أمه مرزوقة عبدالرسول');
    expect(kinLine(g, g.byId(5)!), 'أمها مرزوقة عبدالرسول');
    expect(shortWife('مرزوقة بنت عبدالرسول محمود المبروك محمود الشوبكي'), 'مرزوقة عبدالرسول');
    expect(shortWife('الشيخية 1'), 'الشيخية 1');
  });
}
