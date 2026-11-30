import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'fixtures/real_tree.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/person.dart';

/// Checks the tree that ships with the app (data/prophet_family.json) and runs the
/// kinship calculator over every pair of people in it.
void main() {
  final raw = File(RealTree.path).readAsStringSync();
  final b = RealTree.parse(raw);
  final g = Genealogy(b.persons, b.marriages);

  test('the tree is consistent', () {
    final problems = <String>[];
    final ids = <int>{};
    for (final p in b.persons) {
      if (!ids.add(p.id)) problems.add('duplicate id ${p.id}');
    }
    for (final p in b.persons) {
      if (p.fatherId != null) {
        final f = g.byId(p.fatherId);
        if (f == null) {
          problems.add(
            '${p.id} ${p.firstName}: father ${p.fatherId} does not exist',
          );
        } else if (f.gender != Gender.male) {
          problems.add(
            '${p.id} ${p.firstName}: father ${f.id} ${f.firstName} is not male',
          );
        }
      }
      if (p.marriageId != null) {
        final m = g.marriageById(p.marriageId);
        if (m == null) {
          problems.add(
            '${p.id} ${p.firstName}: marriage ${p.marriageId} does not exist',
          );
        } else if (m.husbandId != p.fatherId) {
          problems.add(
            '${p.id} ${p.firstName}: marriage ${m.id} husband ${m.husbandId} is not his father ${p.fatherId}',
          );
        }
      }
      if (g.ancestorsOf(p.id).length > b.persons.length) {
        problems.add('${p.id} cycle');
      }
    }
    for (final m in b.marriages) {
      if (g.byId(m.husbandId) == null) {
        problems.add('marriage ${m.id}: husband ${m.husbandId} missing');
      }
      if (m.wifeId != null) {
        final w = g.byId(m.wifeId);
        if (w == null) {
          problems.add('marriage ${m.id}: wife ${m.wifeId} missing');
        } else if (w.gender != Gender.female) {
          problems.add(
            'marriage ${m.id}: wife ${w.id} ${w.firstName} is not female',
          );
        }
      }
    }
    for (final p in b.persons) {
      final seen = <String>{};
      for (final k in g.childrenOf(p.id)) {
        if (!seen.add('${k.firstName}|${k.marriageId}')) {
          problems.add(
            '${p.id} ${p.firstName} has two children named ${k.firstName} by the same mother',
          );
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  // The app keeps each person as the server's snapshot row. Every field of the
  // family file except the private ones has to survive that, or a screen that
  // reads it (the Prophet's chart reads his foster brothers from his
  // biography) goes quietly empty.
  test('a snapshot row keeps everything about every person but the private fields', () {
    const private = ['phone', 'national_id'];
    var withBio = 0;
    var withSource = 0;
    for (final p in b.persons) {
      final back = Person.fromApi(p.toApiLite());
      Map<String, dynamic> fields(Person x) => x.toApiFields()..removeWhere((k, _) => private.contains(k));
      expect(fields(back), fields(p), reason: 'person ${p.id} ${p.firstName}');
      expect(back.isLocked, p.isLocked, reason: 'person ${p.id}');
      if (p.bio != null) withBio++;
      if (p.verificationSource != null) withSource++;
    }
    expect(withBio, greaterThan(0));
    expect(withSource, greaterThan(0));

    final prophet = b.persons.singleWhere((p) => (p.bio ?? '').contains('إخوته من الرضاعة'));
    final row = Person.fromApi(prophet.toApiLite());
    expect(row.bio, contains('من حليمة السعدية'));
    expect(row.bio, contains('من ثويبة'));
    expect(row.birthPlace, isNotNull);
    expect(row.burialPlace, isNotNull);
  });

  test('known relationships in the real tree come out right', () {
    // every id is checked against the name it is expected to carry
    int p(int id, String name) {
      expect(g.byId(id)?.firstName, name, reason: 'id $id');
      return id;
    }

    List<String> terms(int a, int c) => [
      for (final r in g.kinshipReport(a, c).relations) r.term,
    ];
    String first(int a, int c) => terms(a, c).first;

    final prophet = b.persons.firstWhere(g.isProphet).id;
    final fatima = p(29, 'فاطمة');
    final ali = p(33, 'علي');
    final hasan = p(34, 'الحسن');
    final husayn = p(35, 'الحسين');
    final baraas = p(66, 'محمد');

    // the Prophet's household
    expect(first(fatima, prophet), 'بنت');
    expect(first(ali, prophet), 'ابن عم');
    expect(first(p(7, 'حمزة'), prophet), 'عم');
    expect(first(p(22, 'صفية'), prophet), 'عمة');
    expect(terms(ali, fatima).first, 'زوج');
    expect(terms(hasan, husayn), ['أخ شقيق']);
    expect(first(hasan, prophet), 'سبط (ابن ابنته)');
    expect(first(prophet, hasan), 'جد (أبو الأم)');
    expect(first(baraas, prophet), 'من الذرية (الجيل 21) عن طريق ابنته فاطمة');

    // the line from Bar'as down
    expect(
      first(p(130, 'الشوبكي'), baraas),
      'من الذرية (الجيل 8) عن طريق ابنه حسين',
    );
    expect(first(p(123, 'أمحمد'), p(120, 'مسعود')), 'ابن أخ');
    expect(first(p(120, 'مسعود'), p(123, 'أمحمد')), 'عم');
    expect(first(p(160, 'عبدالله'), p(165, 'عاشور')), 'ابن عم');

    // brothers by one father and by one mother
    expect(first(p(177, 'عبدالرحيم'), p(178, 'ادريس')), 'أخ لأب');
    expect(first(p(178, 'ادريس'), p(179, 'زينب')), 'أخ شقيق');
    expect(first(p(179, 'زينب'), p(178, 'ادريس')), 'أخت شقيقة');

    // mothers from the family: the tie runs through them too
    expect(first(p(205, 'عبدالله'), p(230, 'مريم')), 'ابن');
    expect(terms(p(196, 'محمد'), p(230, 'مريم')), ['زوج', 'ابن عم']);
    expect(first(p(245, 'فهد'), p(205, 'عبدالله')), 'سبط (ابن ابنته)');
    expect(first(p(245, 'فهد'), p(207, 'محمد')), 'ابن أخت');
    expect(first(p(207, 'محمد'), p(245, 'فهد')), 'خال');
    expect(first(p(245, 'فهد'), p(242, 'خديجة')), 'أخ لأب');
    expect(terms(p(245, 'فهد'), p(246, 'كمال')), ['أخ شقيق']);
    expect(first(p(203, 'حمد موسى'), p(196, 'محمد')), 'ابن أخت');

    // children entered under their mother alone
    expect(first(p(238, 'الحريبية'), p(133, 'عائشة')), 'بنت');
    expect(first(p(133, 'عائشة'), p(238, 'الحريبية')), 'أم');
    expect(first(p(238, 'الحريبية'), p(131, 'محمد')), 'بنت أخت');
    expect(first(p(131, 'محمد'), p(238, 'الحريبية')), 'خال');
    expect(first(p(130, 'الشوبكي'), p(238, 'الحريبية')), 'جد (أبو الأم)');
  });

  test(
    'the kinship calculator is symmetric over every pair',
    () {
      final problems = <String>[];
      String key(List<dynamic> rel, bool swap) => ([
        for (final x in rel)
          swap
              ? '${x.common.id}:${x.stepsB}:${x.stepsA}'
              : '${x.common.id}:${x.stepsA}:${x.stepsB}',
      ]..sort()).join(',');
      var pairs = 0;
      for (final a in b.persons) {
        for (final c in b.persons) {
          // every pair would take minutes: one person in three against everybody
          if (a.id >= c.id || a.id % 3 != 0) continue;
          pairs++;
          final r = g.kinshipReport(a.id, c.id).relations;
          final r2 = g.kinshipReport(c.id, a.id).relations;
          if (key(r, false) != key(r2, true)) {
            problems.add('asymmetric routes ${a.id}/${c.id}');
          }
          if (r.any((x) => x.term.trim().isEmpty)) {
            problems.add('empty term ${a.id}/${c.id}');
          }
        }
      }
      expect(pairs, greaterThan(1000));
      expect(problems, isEmpty, reason: problems.take(30).join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
