import 'dart:convert';

import '../models/marriage.dart';
import '../models/person.dart';

const _mask = 'محجوب للخصوصية';

/// The twin of `JsonExporter` (backend), for an export made without a
/// connection: the same file, with the same fields hidden. [persons] carry
/// their phones when [includeSensitive].
String exportJson(Iterable<Person> persons, {required bool includeSensitive, DateTime? now}) {
  final sorted = persons.toList()..sort((a, b) => a.id.compareTo(b.id));
  final at = (now ?? DateTime.now()).toUtc().toIso8601String().split('.').first;
  return const JsonEncoder.withIndent('    ').convert({
    'app': 'نسب برعاص',
    'exportedAt': '$at+00:00',
    'format': 'JSON',
    'totalPersons': sorted.length,
    'data': [
      for (final p in sorted)
        {
          'id': p.id,
          'name': p.firstName,
          'nickname': p.nickname,
          'fatherId': p.fatherId,
          'marriageId': p.marriageId,
          'birthYear': p.birthYear,
          'deathYear': p.deathYear,
          'currentPlace': includeSensitive || !p.isAlive ? p.currentPlace : _mask,
          'verification': p.verification.apiValue,
          'phone': includeSensitive ? p.phone : _mask,
        },
    ],
  });
}

/// The twin of `GedcomExporter` (backend): GEDCOM 5.5.1, one FAM per marriage;
/// children whose marriage is unknown get a family keyed on the father. The
/// residence of the living is left out unless [includeSensitive].
String exportGedcom(Iterable<Person> persons, Iterable<Marriage> marriages, {required bool includeSensitive}) {
  final people = persons.toList()..sort((a, b) => a.id.compareTo(b.id));
  final wives = marriages.toList()..sort((a, b) => a.id.compareTo(b.id));
  final out = [
    '0 HEAD',
    '1 SOUR NASAB_BARAAS',
    '2 NAME نسب برعاص',
    '1 GEDC',
    '2 VERS 5.5.1',
    '2 FORM LINEAGE-LINKED',
    '1 CHAR UTF-8',
    '1 LANG Arabic',
  ];

  final byId = {for (final m in wives) m.id: m};
  String? familyOf(Person p) {
    final father = p.fatherId;
    if (father == null) return null;
    final m = byId[p.marriageId];
    return m != null && m.husbandId == father ? 'M${m.id}' : 'D$father';
  }

  final families = <String, ({int husband, List<int> children})>{
    for (final m in wives) 'M${m.id}': (husband: m.husbandId, children: <int>[]),
  };
  for (final p in people) {
    final k = familyOf(p);
    if (k != null) families.putIfAbsent(k, () => (husband: p.fatherId!, children: <int>[])).children.add(p.id);
  }
  final ref = {for (final (i, k) in families.keys.indexed) k: '@F${i + 1}@'};
  final ofHusband = <int, List<String>>{};
  families.forEach((k, f) => (ofHusband[f.husband] ??= []).add(k));
  final ids = {for (final p in people) p.id};

  for (final p in people) {
    out
      ..add('0 @I${p.id}@ INDI')
      ..add('1 NAME ${_line(p.firstName)}')
      ..add('1 SEX ${p.gender == Gender.male ? 'M' : 'F'}');
    if (p.nickname != null) out.add('1 NICK ${_line(p.nickname!)}');
    if (p.birthYear != null || p.birthPlace != null) {
      out.add('1 BIRT');
      if (p.birthYear != null) out.add('2 DATE ${_year(p.birthYear!)}');
      if (p.birthPlace != null) out.add('2 PLAC ${_line(p.birthPlace!)}');
    }
    if (!p.isAlive) {
      out.add('1 DEAT Y');
      if (p.deathYear != null) out.add('2 DATE ${_year(p.deathYear!)}');
    }
    if (p.burialPlace != null) out.addAll(['1 BURI', '2 PLAC ${_line(p.burialPlace!)}']);
    if (p.currentPlace != null && (includeSensitive || !p.isAlive)) {
      out.addAll(['1 RESI', '2 PLAC ${_line(p.currentPlace!)}']);
    }
    if (p.bio != null) out.add('1 NOTE ${_line(p.bio!)}');
    final k = familyOf(p);
    if (k != null) out.add('1 FAMC ${ref[k]}');
    for (final own in ofHusband[p.id] ?? const <String>[]) {
      out.add('1 FAMS ${ref[own]}');
    }
  }

  families.forEach((k, f) {
    out.add('0 ${ref[k]} FAM');
    if (ids.contains(f.husband)) out.add('1 HUSB @I${f.husband}@');
    for (final c in f.children) {
      out.add('1 CHIL @I$c@');
    }
  });
  out.add('0 TRLR');
  return '${out.join('\n')}\n';
}

String _year(int y) => y < 0 ? '${-y} B.C.' : '$y';

/// GEDCOM values are single-line.
String _line(String v) => v.replaceAll(RegExp(r'\s*(?:\r\n|[\n\v\f\r\u0085\u2028\u2029])\s*'), ' ').trim();
