import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/screens/family_card_screen.dart';
import 'package:nasab_app/screens/person_chart.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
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

  test('the search does not find the names above كعب', () {
    final kaab = g.kaab!;
    expect(g.search('لؤي'), isEmpty);
    expect(g.search('كعب').map((p) => p.id), contains(kaab.id));
    expect(g.search('ا').where((p) => g.isAboveKaab(p.id)), isEmpty);
    expect(g.search('هاشم').map((p) => p.id), contains(1));
  });

  testWidgets('the tree\'s search does not find them either', (tester) async {
    phone(tester, height: 1200);
    await tester.pumpWidget(
      await testApp(memoryStore(persons: g.persons, marriages: g.marriages, selectedId: 66)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tree-search')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('tree-search-field'));
    await tester.enterText(field, 'لؤي');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);
    await tester.enterText(field, 'كعب');
    await tester.pumpAndSettle();
    expect(find.text('#${g.kaab!.id}'), findsOneWidget);
    expect(find.textContaining('لؤي'), findsNothing);
  });

  testWidgets('no screen of the first names writes a name above كعب', (tester) async {
    phone(tester, height: 6000);
    final kaab = g.kaab!;
    final others = {for (final p in g.persons) if (!g.isAboveKaab(p.id)) p.firstName};
    final above = {
      for (final p in g.persons)
        if (g.isAboveKaab(p.id) && !others.contains(p.firstName)) p.firstName,
    };
    expect(above, containsAll(['لؤي', 'غالب', 'آدم']));
    final store = memoryStore(persons: g.persons, marriages: g.marriages, selectedId: kaab.id);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();

    final written = {for (final p in g.persons) ...[p.bio, p.verificationSource]}.nonNulls.toSet();
    var read = 0;
    void clean(String where) {
      for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
        final text = w.text.toPlainText();
        read++;
        // What was written in a record (its source, its biography) is data.
        if (written.contains(text)) continue;
        final words = text.split(RegExp(r'[^\u0621-\u064A]+')).toSet();
        expect(words.intersection(above), isEmpty, reason: '$where: «$text»');
      }
      expect(tester.takeException(), isNull, reason: where);
    }

    final line = g.ancestorsOf(1).where((p) => !g.isAboveKaab(p.id)).toList();
    expect(line, hasLength(6));
    for (final p in line) {
      store.select(p.id);
      await tester.tap(find.text('الرئيسية'));
      await tester.pumpAndSettle();
      expect(find.text('الشخص المحدد'), findsOneWidget);
      clean('home page of ${p.firstName}');

      await tester.tap(find.text('الشجرة'));
      await tester.pumpAndSettle();
      for (final tab in ['السلسلة', 'المخطط', 'النسب', 'البطون', 'الفروع']) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        if (tab == 'المخطط') {
          // It opens on برعاص: go to the name, as a tap on it does.
          tester.widget<PersonChartView>(find.byType(PersonChartView)).onCenter!(p);
          await tester.pumpAndSettle();
          expect(tester.widget<PersonChartView>(find.byType(PersonChartView)).person.id, p.id);
        }
        clean('$tab of ${p.firstName}');
      }

      await tester.tap(find.text('القرابة'));
      await tester.pumpAndSettle();
      for (final at in [0, 1]) {
        tester.widget<PersonField>(find.byType(PersonField).at(at)).onChanged(p.id);
        tester.widget<PersonField>(find.byType(PersonField).at(1 - at)).onChanged(4);
        await tester.pumpAndSettle();
        expect(find.textContaining('بالنسبة إلى', findRichText: true), findsWidgets);
        clean('calculator of ${p.firstName}');
      }

      final home = tester.element(find.byType(Scaffold).first);
      openPerson(home, p.id);
      await tester.pumpAndSettle();
      clean('person card of ${p.firstName}');
      Navigator.pop(tester.element(find.byType(PersonDetailScreen)));
      await tester.pumpAndSettle();
      openFamilyCard(home, p.id);
      await tester.pumpAndSettle();
      clean('family card of ${p.firstName}');
      Navigator.pop(tester.element(find.byType(FamilyCardScreen)));
      await tester.pumpAndSettle();
    }
    expect(read, greaterThan(1000));
  });
}
