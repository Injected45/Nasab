import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'fixtures/sample_data.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  test('nasab: بنت for females, أبي after بن, ﷺ only for the Prophet', () {
    final g = Genealogy(const [
      Person(id: 1, firstName: 'هاشم'),
      Person(id: 2, firstName: 'عبدالمطلب', fatherId: 1),
      Person(id: 3, firstName: 'صفية', fatherId: 2, gender: Gender.female),
      Person(id: 4, firstName: 'أبو طالب', fatherId: 2),
      Person(id: 5, firstName: 'علي', fatherId: 4),
      Person(id: 6, firstName: 'عبدالله', fatherId: 2),
      Person(id: 7, firstName: 'محمد', fatherId: 6), // the Prophet
      Person(id: 8, firstName: 'فاطمة', fatherId: 7, gender: Gender.female),
      Person(id: 9, firstName: 'محمد', fatherId: 5), // another Muhammad
      Person(id: 10, firstName: 'محمد', fatherId: 4), // another Muhammad
    ], const []);
    expect(g.nasabOf(3), 'صفية بنت عبدالمطلب هاشم');
    expect(g.nasabOf(5), 'علي أبي طالب عبدالمطلب هاشم');
    expect(g.nasabOf(4), 'أبو طالب عبدالمطلب هاشم');
    expect(g.nasabOf(7), 'محمد ﷺ عبدالله عبدالمطلب هاشم');
    expect(g.nasabOf(8), 'فاطمة بنت محمد ﷺ عبدالله عبدالمطلب هاشم');
    // the Prophet is recognised even when the line is cut short
    expect(g.nasabOf(8, limit: 2), 'فاطمة بنت محمد ﷺ');
    expect(g.isProphet(g.byId(7)!), isTrue);
    expect(g.isProphet(g.byId(9)!), isFalse);
    expect(g.isProphet(g.byId(10)!), isFalse);
    expect(g.nameOf(g.byId(9)!), 'محمد');
  });

  test(
    'a marriage can link to the wife as a person; children are found through it',
    () {
      final g = Genealogy(
        const [
          Person(id: 1, firstName: 'محمد'),
          Person(id: 2, firstName: 'فاطمة', fatherId: 1, gender: Gender.female),
          Person(id: 3, firstName: 'علي'),
          Person(id: 4, firstName: 'الحسن', fatherId: 3, marriageId: 101),
          Person(id: 5, firstName: 'ابن آخر', fatherId: 3, marriageId: 102),
        ],
        const [
          Marriage(
            id: 101,
            husbandId: 3,
            wifeName: 'فاطمة',
            originType: 'x',
            wifeId: 2,
          ),
          Marriage(
            id: 102,
            husbandId: 3,
            wifeName: 'أخرى',
            originType: 'x',
            order: 2,
          ),
        ],
      );
      final ms = g.marriagesOfWife(2);
      expect(ms.map((m) => m.husbandId), [3]);
      expect(g.childrenOfMarriage(ms.single).map((c) => c.firstName), [
        'الحسن',
      ]);
      expect(g.marriagesOfWife(1), isEmpty);
      // json round trip keeps the link; old records without it still load
      final back = Marriage.fromJson(ms.single.toJson());
      expect(back.wifeId, 2);
      expect(
        Marriage.fromJson({
          'id': 1,
          'husbandId': 3,
          'wifeName': 'ز',
          'originType': 'x',
        }).wifeId,
        isNull,
      );
      expect(back.withoutWifeLink().wifeId, isNull);
    },
  );

  test('what is written about a wife from outside survives every copy of the marriage', () {
    const m = Marriage(id: 1, husbandId: 3, wifeName: 'سعاد', originType: Marriage.outsideLabel, wifeInfo: 'القبيلة: العواقير');
    for (final copy in [Marriage.fromApi(m.toApi()), Marriage.fromJson(m.toJson()), m.withoutWifeLink()]) {
      expect(copy.wifeInfo, 'القبيلة: العواقير');
    }
    expect(Marriage.composeInfo(fullName: ' سعاد علي حسن سالم ', tribe: 'العواقير', other: 'أخبارها'),
        'الاسم الرباعي: سعاد علي حسن سالم\nالقبيلة: العواقير\nأخبارها');
    expect(Marriage.composeInfo(tribe: 'العواقير'), 'القبيلة: العواقير');
    expect(Marriage.composeInfo(fullName: ' ', tribe: '', other: '\n'), isNull);
  });

  test(
    'connection to the Prophet runs through the mother when the line goes through a daughter',
    () {
      final g = Genealogy(
        const [
          Person(id: 1, firstName: 'عبدالمطلب'),
          Person(id: 2, firstName: 'عبدالله', fatherId: 1),
          Person(id: 3, firstName: 'محمد', fatherId: 2), // the Prophet
          Person(id: 4, firstName: 'فاطمة', fatherId: 3, gender: Gender.female),
          Person(id: 5, firstName: 'أبو طالب', fatherId: 1),
          Person(id: 6, firstName: 'علي', fatherId: 5),
          Person(id: 7, firstName: 'الحسن', fatherId: 6, marriageId: 101),
          Person(id: 8, firstName: 'زيد', fatherId: 3), // a son
        ],
        const [
          Marriage(
            id: 101,
            husbandId: 6,
            wifeName: 'فاطمة',
            originType: 'x',
            wifeId: 4,
          ),
        ],
      );
      final hasan = g.byId(7)!;
      expect(g.motherOf(hasan)?.firstName, 'فاطمة');
      final path = g.pathToProphet(hasan)!;
      expect(path.map((s) => (s.$1.firstName, s.$2)).toList(), [
        ('فاطمة', true),
        ('محمد', false),
      ]);
      expect(g.pathToProphet(g.byId(8)!)!.length, 1); // his son: one step
      expect(g.pathToProphet(g.byId(3)!), isNull); // the Prophet himself
      expect(
        g.pathToProphet(g.byId(5)!),
        isNull,
      ); // a cousin line has no parent path to him
      // the closest tie is the direct one, through his mother Fatima
      expect(g.kinship(7, 3)!.common.firstName, 'محمد');
      expect(g.kinship(7, 3)!.relationAr, 'سبط (ابن ابنته)');
      // and the nasabs also meet at Abdulmuttalib
      expect(
        g
            .kinshipReport(7, 3)
            .relations
            .any((r) => r.common.firstName == 'عبدالمطلب'),
        isTrue,
      );
    },
  );

  test('kinship wording is feminine for a woman', () {
    final g = Genealogy(const [
      Person(id: 1, firstName: 'عبدالمطلب'),
      Person(id: 2, firstName: 'عبدالله', fatherId: 1),
      Person(id: 3, firstName: 'محمد', fatherId: 2),
      Person(id: 4, firstName: 'البيضاء', fatherId: 1, gender: Gender.female),
      Person(id: 5, firstName: 'الحارث', fatherId: 1),
    ], const []);
    expect(g.kinship(4, 3)!.relationAr, 'عمة');
    expect(g.kinship(5, 3)!.relationAr, 'عم');
  });

  test('stage defaults to 5 and survives json round-trip', () {
    expect(const Person(id: 1, firstName: 'أ').stage, 5);
    final p = const Person(id: 2, firstName: 'ب', stage: 3);
    expect(
      Person.fromJson(
        jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>,
      ).stage,
      3,
    );
    // records saved before stages existed load as stage 5
    final old = p.toJson()..remove('stage');
    expect(Person.fromJson(old).stage, 5);
    expect(p.copyWith(firstName: 'ج').stage, 3);
  });

  test('seed has prototype counts', () {
    expect(samplePersons.length, 10);
    expect(sampleMarriages.length, 4);
    expect(sampleEvents.length, 3);
  });

  test('every seed person round-trips through JSON', () {
    for (final p in samplePersons) {
      final json = jsonEncode(p.toJson());
      final back = Person.fromJson(jsonDecode(json) as Map<String, dynamic>);
      expect(back.toJson(), p.toJson());
    }
  });

  test('marriage round-trips', () {
    final m = sampleMarriages.first;
    expect(Marriage.fromJson(m.toJson()).toJson(), m.toJson());
  });

  test('copyWith can clear nullable fields', () {
    final p = samplePersons[5];
    expect(p.copyWith(phone: null).phone, isNull);
    expect(p.copyWith().phone, p.phone);
  });

  test('formatYear handles BCE', () {
    expect(Person.formatYear(-120), '120 ق.م');
    expect(Person.formatYear(null), 'غير محدد');
  });
}
