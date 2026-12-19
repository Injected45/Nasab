import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/widgets/family_card_view.dart';
import 'package:nasab_app/widgets/person_picker.dart';

import 'fixtures/real_tree.dart';
import 'helpers.dart';

/// Owner, 2026-12-19: the short lines of names, the person pickers and the box
/// above a family card stop at كعب too.
void main() {
  late Genealogy g;
  setUpAll(() async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
  });

  void phone(WidgetTester tester, {double height = 3000}) {
    tester.view.physicalSize = Size(430, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  test('a short line ends at كعب, and is as it was for everyone further down', () {
    final kaab = g.kaab!;
    expect(personLineage(g, kaab), isNot(contains('لؤي')));
    var near = 0;
    for (final p in g.persons.where((p) => !g.isAboveKaab(p.id))) {
      final line = g.ancestorsOf(p.id).take(5).toList();
      if (line.any((a) => g.isAboveKaab(a.id))) {
        near++;
        expect(g.shownNasabOf(p.id, limit: 5), endsWith('كعب'), reason: '${p.id}');
      } else {
        expect(g.shownNasabOf(p.id, limit: 5), g.nasabOf(p.id, limit: 5), reason: '${p.id}');
      }
    }
    expect(near, greaterThanOrEqualTo(4));
  });

  testWidgets('home page and the tree box: the line of مرة is «مرة كعب»', (tester) async {
    phone(tester);
    final murra = g.kidsOf(g.kaab!).firstWhere((p) => p.firstName == 'مرة');
    await tester.pumpWidget(
      await testApp(memoryStore(persons: g.persons, marriages: g.marriages, selectedId: murra.id)),
    );
    await tester.pumpAndSettle();
    expect(find.text('مرة كعب'), findsOneWidget);
    expect(find.textContaining('لؤي'), findsNothing);
  });

  testWidgets('the picker offers everyone but the names above كعب', (tester) async {
    phone(tester, height: 1200);
    await tester.pumpWidget(
      await testApp(memoryStore(persons: g.persons, marriages: g.marriages, selectedId: 66)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('القرابة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PersonField).first);
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'ابحث بالاسم أو اللقب...');
    final rows = find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile));

    await tester.enterText(search, 'لؤي');
    await tester.pumpAndSettle();
    expect(rows, findsNothing);
    expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);

    await tester.enterText(search, 'كعب');
    await tester.pumpAndSettle();
    expect(find.descendant(of: rows, matching: find.text('#${g.kaab!.id}')), findsOneWidget);
    expect(find.descendant(of: rows, matching: find.textContaining('لؤي')), findsNothing);
  });

  testWidgets('no box above كعب on his family card; his son keeps the box of كعب', (tester) async {
    phone(tester, height: 956);
    Future<void> show(int id) async {
      await tester.pumpWidget(
        MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(id)!), genealogy: g)),
      );
      await tester.pumpAndSettle();
    }

    await show(g.kaab!.id);
    expect(find.textContaining('لؤي'), findsNothing);
    expect(tester.takeException(), isNull);
    await show(g.kidsOf(g.kaab!).first.id);
    expect(find.text('والده كعب'), findsOneWidget);
  });
}
