import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/bundled_data.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final raw = File('data/prophet_family.json').readAsStringSync();

  test('the bundled file is a complete tree from Adam to the Bara\'is', () {
    final b = BundledData.parse(raw);
    expect(b.persons.length, greaterThan(200));
    final g = Genealogy(b.persons, b.marriages);
    final bar = b.persons.firstWhere((p) => p.nickname == 'برعاص');
    final line = g.lineFromRoot(bar);
    expect(g.nameOf(line.first), 'آدم');
    expect(line.length, 81);
    expect(line.any(g.isProphet), isTrue);
    expect(g.byId(b.selectedId), isNotNull);
  });

  test('no invented documentation text is shipped with the names', () {
    final b = BundledData.parse(raw);
    for (final p in b.persons.where((p) => p.id > 118)) {
      expect(p.verificationSource, isNull, reason: p.firstName);
      expect(p.bio, isNull, reason: p.firstName);
    }
  });

  test('a fresh install starts from the bundled tree', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final b = BundledData.parse(raw);
    expect(await b.adopt(prefs), isFalse);
    final store = FamilyStore.load(
      prefs,
      persons: b.persons,
      marriages: b.marriages,
      events: b.events,
      selectedId: b.selectedId,
    );
    expect(store.persons.length, b.persons.length);
    expect(store.genealogy.nameOf(store.selected!), 'محمد');
  });

  test('an older tree on the phone is kept aside and replaced once', () async {
    SharedPreferences.setMockInitialValues({
      'nasab_state_v1':
          '{"persons":[],"marriages":[],"events":[],"pending":[],"role":"superAdmin","hideSensitive":true,"selectedId":1}',
    });
    final prefs = await SharedPreferences.getInstance();
    final b = BundledData.parse(raw);
    expect(await b.adopt(prefs), isTrue);
    expect(prefs.getString('nasab_state_v1'), isNull);
    expect(prefs.getString(BundledData.backupKey), contains('"persons":[]'));
    final store = FamilyStore.load(
      prefs,
      persons: b.persons,
      marriages: b.marriages,
      events: b.events,
      selectedId: b.selectedId,
    );
    expect(store.persons.length, b.persons.length);

    // a later edit on the phone is kept: the same file version does not replace it again
    store.select(b.persons.first.id);
    await prefs.setString('nasab_state_v1', '{"persons":[]}');
    expect(await b.adopt(prefs), isFalse);
    expect(prefs.getString('nasab_state_v1'), '{"persons":[]}');
  });

  test('the fingerprint changes when the file changes', () {
    expect(BundledData.fingerprint(raw), BundledData.fingerprint(raw));
    expect(
      BundledData.fingerprint(raw),
      isNot(BundledData.fingerprint('$raw ')),
    );
  });
}
