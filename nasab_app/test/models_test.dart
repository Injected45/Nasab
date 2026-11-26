import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/seed_data.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

void main() {
  test('seed has prototype counts', () {
    expect(seedPersons.length, 10);
    expect(seedMarriages.length, 4);
    expect(seedEvents.length, 3);
  });

  test('every seed person round-trips through JSON', () {
    for (final p in seedPersons) {
      final json = jsonEncode(p.toJson());
      final back = Person.fromJson(jsonDecode(json) as Map<String, dynamic>);
      expect(back.toJson(), p.toJson());
    }
  });

  test('marriage round-trips', () {
    final m = seedMarriages.first;
    expect(Marriage.fromJson(m.toJson()).toJson(), m.toJson());
  });

  test('copyWith can clear nullable fields', () {
    final p = seedPersons[5];
    expect(p.copyWith(phone: null).phone, isNull);
    expect(p.copyWith().phone, p.phone);
  });

  test('formatYear handles BCE', () {
    expect(Person.formatYear(-120), '120 ق.م');
    expect(Person.formatYear(null), 'غير محدد');
  });
}
