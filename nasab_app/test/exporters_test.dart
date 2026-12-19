import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/exporters.dart';

import 'fixtures/seed_data.dart';

/// The export made on the device. The same expectations, on the same family, as
/// the server's `ExportTest.php`: the two must make the same file.
void main() {
  Map<String, dynamic> json({required bool sensitive}) =>
      jsonDecode(exportJson(seedPersons, includeSensitive: sensitive, now: DateTime.utc(2026, 12, 19, 8))) as Map<String, dynamic>;
  Map<String, dynamic> row(Map<String, dynamic> file, int id) =>
      (file['data'] as List).cast<Map<String, dynamic>>().firstWhere((p) => p['id'] == id);

  test('JSON keeps or hides the phones and where the living are', () {
    final open = json(sensitive: true), hidden = json(sensitive: false);
    expect((open['app'], open['totalPersons'], open['exportedAt']), ('نسب برعاص', 10, '2026-12-19T08:00:00+00:00'));
    expect(row(open, 6)['phone'], '+218-91-0000001');
    expect(row(hidden, 6)['phone'], 'محجوب للخصوصية');
    expect(row(hidden, 6)['currentPlace'], 'محجوب للخصوصية');
    expect(row(hidden, 4)['currentPlace'], 'البيضاء', reason: 'the deceased keep theirs');
  });

  test('GEDCOM has every person, family and place it may show', () {
    final ged = exportGedcom(seedPersons, seedMarriages, includeSensitive: false);
    final lines = ged.trim().split('\n');
    expect((lines.first, lines.last), ('0 HEAD', '0 TRLR'));
    for (final line in ['1 NAME سالم', '0 @I4@ INDI', '1 HUSB @I3@', '1 CHIL @I4@', '1 CHAR UTF-8', '2 DATE 120 B.C.']) {
      expect(lines, contains(line));
    }
    String of(int id) => RegExp('0 @I$id@ INDI\n(.*?)\n0 @', dotAll: true).firstMatch(ged)!.group(1)!;
    expect(of(6), isNot(contains('1 RESI')));
    expect(of(4), contains('1 RESI'));
    expect(exportGedcom(seedPersons, seedMarriages, includeSensitive: true), contains('طرابلس'));
  });
}
