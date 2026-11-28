import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'fixtures/sample_data.dart';
import 'package:nasab_app/domain/exporters.dart';

void main() {
  test('JSON export masks phones when not sensitive', () {
    final out =
        jsonDecode(exportJson(samplePersons, includeSensitive: false)) as Map;
    expect(out['app'], 'نسب برعاص');
    expect(out['totalPersons'], 10);
    final p6 = (out['data'] as List).firstWhere((e) => e['id'] == 6);
    expect(p6['phone'], 'محجوب للخصوصية');
  });

  test('JSON export keeps phones when sensitive', () {
    final out =
        jsonDecode(exportJson(samplePersons, includeSensitive: true)) as Map;
    final p6 = (out['data'] as List).firstWhere((e) => e['id'] == 6);
    expect(p6['phone'], '+218-91-0000001');
  });

  test('GEDCOM export is structurally valid', () {
    final ged = exportGedcom(samplePersons, sampleMarriages);
    final lines = ged.trim().split('\n');
    expect(lines.first, '0 HEAD');
    expect(lines.last, '0 TRLR');
    expect(ged, contains('1 NAME سالم'));
    expect(ged, contains('0 @I4@ INDI'));
    expect(ged, contains('1 FAMC @F'));
    expect(ged, contains('1 HUSB @I3@'));
    expect(ged, contains('1 CHIL @I4@'));
    expect(ged, contains('1 CHAR UTF-8'));
  });
}
