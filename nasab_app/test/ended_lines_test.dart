import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/models/tree_scope.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/ui_memory.dart';
import 'package:nasab_app/domain/family_card.dart';
import 'package:nasab_app/widgets/gem.dart';
import 'package:nasab_app/widgets/family_card_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/real_tree.dart';
import 'fixtures/scoped_tree.dart';
import 'helpers.dart';

/// Owner, 2026-12-26: a deceased person of the offspring of حسين بن محمد برعاص
/// with no children stands on the tree page in a bright red box, sons and
/// daughters alike, and can still be given a wife and children later.
void main() {
  late RealTree t;
  late Genealogy g;
  setUpAll(() async {
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
  });

  test('the pinned id is حسين, son of برعاص', () {
    final h = g.byId(Genealogy.husaynId)!;
    expect(h.firstName, 'حسين');
    expect(g.byId(h.fatherId)!.nickname, 'برعاص');
  });

  test('the deceased with no children under حسين, men and women, and nobody else', () {
    for (final p in t.persons) {
      final expected = !p.isAlive && g.kidsOf(p).isEmpty && g.isUnder(p.id, 119) && p.fatherId != null;
      expect(g.hasEnded(p), expected, reason: '${p.id} ${p.firstName}');
    }
    expect(g.endedLines, containsAll([206, 207, 210, 139, 143]));
    expect(g.endedLines, isNot(contains(208)), reason: 'alive');
    expect(g.endedLines, isNot(contains(120)), reason: 'a brother of حسين');
    for (final other in [238, 239, 240, 241]) {
      expect(g.endedLines, isNot(contains(other)), reason: 'under his mother: of another family');
    }
    expect(g.endedLines, hasLength(89));
    for (final mother in [174, 195, 230]) {
      expect(g.endedLines, isNot(contains(mother)), reason: 'her children are in her husband\'s branch');
    }
  });

  test('an account that sees a part never takes a daughter married outside it for childless', () {
    for (final branch in [147, 152, 205, null]) {
      final cut = cutTree(t.persons, t.marriages, self: branch == 147 ? 176 : 219, ceiling: 66, branch: branch);
      final part = Genealogy(cut.persons, cut.marriages, scope: cut.scope);
      expect(part.endedLines, {
        for (final p in cut.persons)
          if (g.hasEnded(p)) p.id,
      }, reason: '$branch');
    }
    // حسين himself above the ceiling: still his offspring.
    final low = cutTree(t.persons, t.marriages, self: 219, ceiling: 152, branch: 152);
    final part = Genealogy(low.persons, low.marriages, scope: low.scope);
    expect(part.byId(119), isNull);
    expect(part.endedLines, containsAll([206, 210]));
    expect(low.scope.mothersElsewhere, contains(195));
    expect(TreeScopeInfo.fromApi(low.scope.toApi()).mothersElsewhere, low.scope.mothersElsewhere);
    // A copy saved before the server said so: no woman is called childless.
    final old = TreeScopeInfo.fromApi(low.scope.toApi()..remove('mothers_elsewhere'));
    final before = Genealogy(low.persons, low.marriages, scope: old);
    expect(before.endedLines, contains(206));
    expect(before.endedLines.any((id) => before.byId(id)!.gender == Gender.female), isFalse);
  });

  Future<FamilyStore> open(WidgetTester tester, int selected) async {
    tester.view.physicalSize = const Size(430, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The first time the tree opens, برعاص already shows his sons.
    SharedPreferences.setMockInitialValues({});
    UiMemory.init(await SharedPreferences.getInstance());
    addTearDown(UiMemory.reset);
    final store = memoryStore(persons: t.persons, marriages: t.marriages, selectedId: selected);
    await tester.pumpWidget(await testApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشجرة').last);
    await tester.pumpAndSettle();
    return store;
  }

  /// Writes the screen to NASAB_ENDED_OUT, when it is set, to look at.
  Future<void> shoot(WidgetTester tester, String name) async {
    final shots = Platform.environment['NASAB_ENDED_OUT'];
    if (shots == null) return;
    final view = tester.binding.renderViews.first;
    final bytes = await tester.runAsync(() async {
      final img = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size, pixelRatio: 2);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File('$shots/$name.png').writeAsBytesSync(bytes!);
  }

  /// Whether the plate that carries [id] on the arrow tree is the ruby.
  bool ruby(WidgetTester tester, int id) {
    final ink = tester.widget<Ink>(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Ink)).first);
    return ink.decoration is EndedGem;
  }

  testWidgets('red on the branches, son and daughter; a tap opens the card; a child takes the red off', (tester) async {
    final store = await open(tester, 219);
    // برعاص, then down the line to عبدالله (205).
    final line = [for (final p in g.ancestorsOf(205)) p.id].reversed.toList();
    for (final id in line.sublist(line.indexOf(119))) {
      final name = find.text(g.byId(id)!.firstName);
      final f = id == 119 ? name.last : find.byKey(ValueKey(id));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }
    for (final id in [206, 210]) {
      expect(ruby(tester, id), isTrue, reason: '$id');
    }
    for (final id in [208, 219]) {
      expect(ruby(tester, id), isFalse, reason: '$id is alive');
    }
    expect(tester.takeException(), isNull);
    await shoot(tester, 'tree');

    final added = await store.addPerson(
      const Person(id: 0, firstName: 'ولد', fatherId: 206, isAlive: false),
      selectNew: false,
    );
    expect(added.ok, isTrue, reason: added.message);
    await tester.pumpAndSettle();
    expect(ruby(tester, 206), isFalse);

    await tester.ensureVisible(find.byKey(const ValueKey(210)));
    await tester.tap(find.byKey(const ValueKey(210)));
    await tester.pumpAndSettle();
    expect(find.byType(PersonDetailScreen), findsOneWidget);
  });

  testWidgets('the same ruby on the family card and the upward card', (tester) async {
    tester.view.physicalSize = const Size(1320, 2868);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final gems = find.byKey(const Key('ended-gem'));
    await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(205)!), genealogy: g)));
    expect(gems, findsNWidgets(6)); // 206, 207, 209, 210, 211, 306
    await tester.pumpWidget(MaterialApp(home: FamilyCardView(card: FamilyCard.of(g, g.byId(206)!), genealogy: g)));
    expect(gems, findsOneWidget, reason: 'he himself');
    await tester.pumpWidget(MaterialApp(home: AncestryCardView(card: AncestryCard.of(g, g.byId(206)!)!, genealogy: g)));
    expect(gems, findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every view of the tree draws with a red name selected', (tester) async {
    await open(tester, 206);
    for (final (i, view) in ['المخطط', 'النسب', 'البطون', 'الفروع'].indexed) {
      final tab = find.text(view);
      await tester.tap(tab.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: view);
      await shoot(tester, 'view_$i');
      if (view == 'الفروع') {
        await tester.tap(find.byKey(const Key('branches-own')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ended-206')), findsOneWidget);
      }
    }
  });
}
