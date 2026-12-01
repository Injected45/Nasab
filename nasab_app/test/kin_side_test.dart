import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/person.dart';
import 'fixtures/real_tree.dart';
import 'helpers.dart';

void main() {
  test('on the real tree عبدالونيس and يعقوب are related by the father and by the mother', () {
    final t = RealTree.load();
    final g = Genealogy(t.persons, t.marriages);
    final ya = t.persons.firstWhere((p) => p.firstName == 'يعقوب' && g.nasabOf(p.id, limit: 6).contains('أبوفراج بن محمود بن الشوبكي'));
    final r = g.kinshipReport(282, ya.id);
    expect(r.hasBothSides, isTrue);
    // the father's line meets at عبدالمولى, through fathers only
    final f = r.byFather.first;
    expect(f.common.firstName, 'عبدالمولى');
    expect([for (final p in f.pathA) p.firstName].take(5), ['عبدالونيس', 'صالح', 'أدم', 'عقوب', 'علي']);
    // the mother's line goes through مرزوقة
    expect(r.byMother.first.viaMother, isTrue);
    expect(r.byMother.first.pathA[1].firstName, 'مرزوقة');
  });

  testWidgets('the calculator offers the father/mother side when both exist', (tester) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Person p(int id, String name, int? father, {Gender g = Gender.male, int? mother}) =>
        Person(id: id, firstName: name, fatherId: father, gender: g, motherId: mother);
    final store = memoryStore(
      persons: [
        p(1, 'الجد', null),
        p(2, 'علي', 1),
        p(3, 'مريم', 1, g: Gender.female),
        p(4, 'سالم', 2),
        p(5, 'حسن', 1),
        p(6, 'ناصر', 5, mother: 3),
      ],
      marriages: const [],
      events: const [],
      selectedId: 4,
    );
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('القرابة'));
    await tester.pumpAndSettle();

    final seg = find.byKey(const Key('kin-side'));
    expect(seg, findsOneWidget);
    SegmentedButton<bool> button() => tester.widget<SegmentedButton<bool>>(seg);
    final start = button().selected.single;
    // choose the other side: the selection follows, nothing breaks
    await tester.tap(find.text(start ? 'من جهة الأب' : 'من جهة الأم'));
    await tester.pumpAndSettle();
    expect(button().selected.single, !start);
    expect(tester.takeException(), isNull);
  });
}
