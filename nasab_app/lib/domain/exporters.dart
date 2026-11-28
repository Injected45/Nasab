import 'dart:convert';

import '../models/marriage.dart';
import '../models/person.dart';

String exportJson(List<Person> persons, {required bool includeSensitive}) {
  final payload = {
    'app': 'نسب برعاص',
    'exportedAt': DateTime.now().toIso8601String(),
    'format': 'JSON',
    'totalPersons': persons.length,
    'data': [
      for (final p in persons)
        {
          'id': p.id,
          'name': p.firstName,
          'nickname': p.nickname,
          'fatherId': p.fatherId,
          'marriageId': p.marriageId,
          'birthYear': p.birthYear,
          'deathYear': p.deathYear,
          'currentPlace': p.currentPlace,
          'verification': p.verification.name,
          'phone': includeSensitive ? p.phone : 'محجوب للخصوصية',
          'nationalId': includeSensitive ? p.nationalId : 'محجوب للخصوصية',
        },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// GEDCOM 5.5.1. One FAM record per marriage; children whose marriage is
/// unknown get a synthetic family keyed on the father.
String exportGedcom(List<Person> persons, List<Marriage> marriages) {
  final b = StringBuffer()
    ..writeln('0 HEAD')
    ..writeln('1 SOUR NASAB_BARAAS')
    ..writeln('2 NAME نسب برعاص')
    ..writeln('1 GEDC')
    ..writeln('2 VERS 5.5.1')
    ..writeln('2 FORM LINEAGE-LINKED')
    ..writeln('1 CHAR UTF-8')
    ..writeln('1 LANG Arabic');

  final marriageIds = {for (final m in marriages) m.id: m};
  // Family key: "M<id>" for a real marriage of the same father, else "D<fatherId>".
  String? famKey(Person p) {
    if (p.fatherId == null) return null;
    final m = marriageIds[p.marriageId];
    if (m != null && m.husbandId == p.fatherId) return 'M${m.id}';
    return 'D${p.fatherId}';
  }

  final families = <String, ({int husband, List<int> children})>{};
  for (final m in marriages) {
    families['M${m.id}'] = (husband: m.husbandId, children: []);
  }
  for (final p in persons) {
    final k = famKey(p);
    if (k == null) continue;
    families
        .putIfAbsent(k, () => (husband: p.fatherId!, children: []))
        .children
        .add(p.id);
  }
  final famIndex = <String, int>{};
  var n = 1;
  for (final k in families.keys) {
    famIndex[k] = n++;
  }
  final ids = {for (final p in persons) p.id};

  for (final p in persons) {
    b
      ..writeln('0 @I${p.id}@ INDI')
      ..writeln('1 NAME ${p.firstName}')
      ..writeln('1 SEX ${p.gender.name == 'male' ? 'M' : 'F'}');
    if (p.nickname != null) b.writeln('1 NICK ${p.nickname}');
    if (p.birthYear != null || p.birthPlace != null) {
      b.writeln('1 BIRT');
      if (p.birthYear != null) b.writeln('2 DATE ${_gedYear(p.birthYear!)}');
      if (p.birthPlace != null) b.writeln('2 PLAC ${p.birthPlace}');
    }
    if (!p.isAlive) {
      b.writeln('1 DEAT Y');
      if (p.deathYear != null) b.writeln('2 DATE ${_gedYear(p.deathYear!)}');
    }
    if (p.burialPlace != null) {
      b
        ..writeln('1 BURI')
        ..writeln('2 PLAC ${p.burialPlace}');
    }
    if (p.currentPlace != null) b.writeln('1 RESI\n2 PLAC ${p.currentPlace}');
    if (p.bio != null) b.writeln('1 NOTE ${p.bio}');
    final k = famKey(p);
    if (k != null) b.writeln('1 FAMC @F${famIndex[k]}@');
    families.forEach((key, f) {
      if (f.husband == p.id) b.writeln('1 FAMS @F${famIndex[key]}@');
    });
  }

  families.forEach((key, f) {
    b.writeln('0 @F${famIndex[key]}@ FAM');
    if (ids.contains(f.husband)) b.writeln('1 HUSB @I${f.husband}@');
    for (final c in f.children) {
      b.writeln('1 CHIL @I$c@');
    }
  });

  b.writeln('0 TRLR');
  return b.toString();
}

String _gedYear(int y) => y < 0 ? '${-y} B.C.' : '$y';
