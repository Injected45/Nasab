import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/widgets/logo.dart';

import 'fixtures/real_tree.dart';
import 'fixtures/scoped_tree.dart';
import 'helpers.dart';

/// «الفروع» (owner, 2026-12-26): the families of برعاص, one name at a time.
void main() {
  late RealTree t;
  late Genealogy g;
  setUpAll(() async {
    await (FontLoader('Amiri')
          ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf')))
        .load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
    t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
  });

  Finder head(int id) => find.byKey(ValueKey('branches-head-$id'));
  Finder branch(int id) => find.byKey(ValueKey('branch-$id'));

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<FamilyStore> open(WidgetTester tester, {FamilyStore? store, double height = 1330, double width = 393, double scale = 1}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    store ??= memoryStore(persons: t.persons, marriages: t.marriages, selectedId: 219);
    await tester.pumpWidget(await testApp(store, role: 'member', name: 'المهدي عبدالله محمد أبوفراج'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('الشجرة').last);
    await tap(tester, find.text('الفروع').first);
    return store;
  }

  /// Writes the screen to NASAB_BRANCHES_OUT, when it is set, to look at.
  Future<void> shoot(WidgetTester tester, String name) async {
    final out = Platform.environment['NASAB_BRANCHES_OUT'];
    if (out == null) return;
    await tester.runAsync(() => precacheImage(const AssetImage(NasabLogo.asset), tester.element(find.byType(NasabLogo).first)));
    await tester.pumpAndSettle();
    final view = tester.binding.renderViews.first;
    final bytes = await tester.runAsync(() async {
      final img = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size, pixelRatio: 2);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File('$out/$name.png').writeAsBytesSync(bytes!);
  }

  test('the numbers: every name under each, and the living among them', () {
    for (final p in t.persons) {
      final under = [for (final c in t.persons) if (c.id != p.id && g.ancestorsOf(c.id).any((a) => a.id == p.id)) c];
      expect(g.descendantCount(p.id), under.length, reason: '${p.id}');
      expect(g.livingUnder(p.id), under.where((c) => c.isAlive).length, reason: '${p.id}');
      expect(g.lineChildrenOf(p.id).map((c) => c.id).toSet(), {
        for (final c in under)
          if (g.ancestorsOf(c.id)[1].id == p.id) c.id,
      }, reason: '${p.id}');
    }
  });

  testWidgets('opens where the families divide; a box opens its branch; the path and the arrow lead back', (tester) async {
    await open(tester);
    expect(head(128), findsOneWidget);
    expect(branch(129), findsOneWidget);
    expect(branch(130), findsOneWidget);
    await shoot(tester, '1');

    await tap(tester, branch(130));
    await tap(tester, branch(132));
    expect(head(132), findsOneWidget);
    expect(find.descendant(of: branch(147), matching: find.textContaining('الأحياء', findRichText: true)), findsNothing,
        reason: 'no living name recorded: 0 is not written');
    expect(find.descendant(of: branch(152), matching: find.textContaining('الأحياء 18', findRichText: true)), findsOneWidget);
    await shoot(tester, '2');

    await tap(tester, find.byTooltip('رجوع').first);
    expect(head(130), findsOneWidget, reason: 'one branch back');
    await tap(tester, find.byKey(const ValueKey('branches-path-66')));
    expect(head(66), findsOneWidget);
    for (final brother in [120, 121, 122]) {
      expect(find.byKey(ValueKey('name-$brother')), findsOneWidget, reason: 'the brothers of حسين are reached from برعاص');
    }
    for (var i = 0; i < 2; i++) {
      await tap(tester, find.byTooltip('رجوع').first);
    }
    expect(head(128), findsOneWidget);
    await tap(tester, find.byTooltip('رجوع').first);
    expect(find.text('سلسلة النسب من كعب إلى محمد (برعاص)'), findsOneWidget, reason: 'then out of «الفروع»');
  });

  testWidgets('«فرعي» opens his family; a name opens its card, and coming back finds the same branch', (tester) async {
    final store = await open(tester);
    await tap(tester, find.byKey(const Key('branches-own')));
    expect(head(205), findsOneWidget);
    expect(find.byKey(const ValueKey('ended-206')), findsOneWidget);
    expect(find.byKey(const ValueKey('name-219')), findsOneWidget);
    await shoot(tester, '3');
    await tap(tester, find.byKey(const ValueKey('ended-206')));
    expect(find.byType(PersonDetailScreen), findsOneWidget);
    expect(store.selectedId, 206);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(head(205), findsOneWidget);

    // A name chosen by the search is shown in his family.
    store.select(170);
    await tester.pumpAndSettle();
    expect(head(170), findsOneWidget);
  });

  testWidgets('the card of a branch opens from its own mark, and does not enter the branch', (tester) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('branch-card-130')));
    expect(find.byType(PersonDetailScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(head(128), findsOneWidget);
  });

  testWidgets('a branch opened from the foot of a long page begins at its top', (tester) async {
    await open(tester, height: 700);
    await tap(tester, branch(130));
    await tap(tester, branch(132));
    await tap(tester, branch(155));
    expect(head(155), findsOneWidget);
    expect(tester.getRect(head(155)).top, inInclusiveRange(0, 600));
  });

  testWidgets('an account that sees a part starts at the first name it sees', (tester) async {
    final cut = cutTree(t.persons, t.marriages, self: 219, ceiling: 152, branch: 152);
    final store = memoryStore(persons: cut.persons, marriages: cut.marriages, selectedId: 219);
    fakeOf(store).scope = cut.scope;
    await open(tester, store: store);
    expect(head(152), findsOneWidget);
    expect(find.byKey(const ValueKey('branches-path-152')), findsOneWidget);
    expect(find.text('الشوبكي'), findsNothing);
    await tap(tester, find.byKey(const Key('branches-own')));
    expect(head(205), findsOneWidget);
  });

  testWidgets('the Prophet ﷺ is joined to برعاص; the names between open and fold', (tester) async {
    await open(tester, height: 2700);
    final down = [for (final (p, _) in g.pathToProphet(g.baras!)!.reversed.skip(1)) p];
    Finder name(int id) => find.byKey(ValueKey('column-$id'));
    expect(down.length, 20);
    expect(down.first.firstName, contains('فاطمة'));
    expect(find.textContaining('العمود النبوي الشريف • 20'), findsOneWidget);
    expect(name(g.prophet!.id), findsOneWidget);
    expect(name(66), findsOneWidget);
    expect(name(down.first.id), findsNothing);
    await shoot(tester, 'column_folded');

    await tap(tester, find.byKey(const Key('column-fold')));
    await tap(tester, find.byKey(const Key('column-below')));
    final below = g.ancestorsOf(128).skip(1).takeWhile((p) => p.id != 66).toList().reversed;
    expect(below.map((p) => p.firstName), ['حسين', 'أمحمد', 'علي', 'الحاج عبد', 'مشري', 'عبدالمولى']);
    var above = tester.getTopLeft(name(g.prophet!.id)).dy;
    for (final p in [...down, g.baras!, ...below]) {
      final y = tester.getTopLeft(name(p.id)).dy;
      expect(y, greaterThan(above), reason: '${p.id} in the order of the line');
      above = y;
    }
    expect(tester.getTopLeft(name(down[1].fatherId!)).dy, tester.getTopLeft(name(down.first.id)).dy, reason: 'علي beside فاطمة');
    await shoot(tester, 'column_open');

    await tap(tester, name(down[1].id));
    expect(find.byType(PersonDetailScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('column-fold')));
    expect(name(down.first.id), findsNothing);

    await tap(tester, branch(130));
    expect(name(66), findsNothing, reason: 'only where the page opens');
  });

  testWidgets('the column is only for who sees up to the Prophet ﷺ, and fits a small phone', (tester) async {
    for (final (ceiling, seen) in [(66, false), (g.byId(66)!.fatherId!, false), (g.prophet!.fatherId!, false), (g.byId(g.prophet!.fatherId)!.fatherId!, true)]) {
      if (!g.isUnder(219, ceiling)) continue;
      final cut = cutTree(t.persons, t.marriages, self: 219, ceiling: ceiling, branch: 152);
      final store = memoryStore(persons: cut.persons, marriages: cut.marriages, selectedId: 219);
      fakeOf(store).scope = cut.scope;
      await tester.pumpWidget(const SizedBox());
      await open(tester, store: store, width: 320, scale: 1.3, height: 3200);
      expect(find.byKey(const Key('column-fold')), seen ? findsOneWidget : findsNothing, reason: '$ceiling');
      if (!seen) continue;
      await tap(tester, find.byKey(const Key('column-fold')));
      await tap(tester, find.byKey(const Key('column-below')));
      await shoot(tester, 'column_small');
    }
  });

  testWidgets('every branch draws on a small phone with large letters', (tester) async {
    final store = await open(tester, width: 320, scale: 1.3, height: 2600);
    for (final p in t.persons) {
      if (!g.isUnder(p.id, 66) || g.lineChildrenOf(p.id).isEmpty) continue;
      store.select(p.id);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '${p.id} ${p.firstName}');
    }
  });
}
