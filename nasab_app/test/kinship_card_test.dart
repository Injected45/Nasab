import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/domain/kinship.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/family_card_screen.dart';
import 'package:nasab_app/screens/kinship_card_screen.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/widgets/family_card_view.dart';
import 'package:nasab_app/widgets/person_picker.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus/share_plus.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart' show SharePlatform;

import 'fixtures/real_tree.dart';
import 'helpers.dart';

class FakeShare extends Fake with MockPlatformInterfaceMixin implements SharePlatform {
  ShareParams? shared;
  bool fails = false;

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (fails) throw PlatformException(code: 'no');
    shared = params;
    return const ShareResult('', ShareResultStatus.success);
  }
}

/// Everyone a tie names, each once.
Set<int> peopleOf(Relationship r, Person a, Person b) => {
  a.id,
  b.id,
  for (final p in [...r.pathA, ...r.pathB]) p.id,
  if (r.spouse != null) r.spouse!.id,
};

void main() {
  late Genealogy g;

  setUpAll(() async {
    // The real font, so an overflow found here is one a phone would show.
    final amiri = FontLoader('Amiri')
      ..addFont(rootBundle.load('assets/fonts/Amiri-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    await amiri.load();
    final t = RealTree.load();
    g = Genealogy(t.persons, t.marriages);
  });

  Future<void> pumpCard(WidgetTester tester, Relationship r, Person a, Person b, {double height = 956}) async {
    tester.view.physicalSize = const Size(1320, 3450);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topCenter,
          child: KinshipCardView(
            key: ValueKey('$height-${a.id}-${b.id}-${r.term}'),
            relation: r,
            a: a,
            b: b,
            genealogy: g,
            height: height,
            onOpen: (_) {},
          ),
        ),
      ),
    );
  }

  /// The box of everyone on the card, on the card's own scale. FittedBox never
  /// throws, so the sizes are measured rather than waiting for an error.
  Map<int, Rect> boxes(WidgetTester tester) => {
    for (final e in find
        .byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('card-open-'))
        .evaluate())
      int.parse((e.widget.key! as ValueKey<String>).value.substring('card-open-'.length)): tester.getRect(
        find.byWidget(e.widget),
      ),
  };

  void check(WidgetTester tester, Relationship r, Person a, Person b, double height) {
    final why = '${a.id} and ${b.id}, «${r.term}», height $height';
    expect(tester.takeException(), isNull, reason: why);
    final found = boxes(tester);
    expect(found.keys.toSet(), peopleOf(r, a, b), reason: '$why: every name of the tie, and no other');
    final card = tester.getRect(find.byType(KinshipCardView));
    expect(card.size, Size(FamilyCardView.size.width, height));
    final frame = card.deflate(15);
    final rects = found.values.toList();
    for (var i = 0; i < rects.length; i++) {
      expect(frame.contains(rects[i].topLeft) && frame.contains(rects[i].bottomRight), isTrue, reason: '$why: in the frame');
      // Readable: a name is a little over half as high as its box. The lowest
      // card is the look of 84 names on the shortest phone; the shared image is
      // always the full size.
      expect(rects[i].height, greaterThan(height < 900 ? 12 : 19), reason: '$why: a box too small to read');
      expect(rects[i].width, greaterThan(height < 900 ? 38 : 50), reason: '$why: a box too narrow for a name');
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].deflate(0.5).overlaps(rects[j].deflate(0.5)), isFalse, reason: '$why: boxes over one another');
      }
    }
  }

  // The longest and the most uneven ties found over all the pairs of the tree.
  // (118, 187) and (3, 110) go above كعب, so the app offers no card of them: they
  // stay here as the longest lines the layout can be given.
  const extremes = [
    (118, 187), (3, 110), (190, 301), (191, 305), (64, 305), (29, 123), (44, 303), (30, 47), (26, 301), (216, 4), (66, 4),
  ];

  for (final height in [FamilyCardView.size.height, FamilyCardView.minHeight, FamilyCardView.maxHeight]) {
    testWidgets('the longest and the most uneven ties fit a card ${height.toInt()} high, every name on it', (tester) async {
      var longest = 0;
      for (final (x, y) in extremes) {
        final a = g.byId(x)!, b = g.byId(y)!;
        for (final r in g.kinshipReport(x, y).relations) {
          await pumpCard(tester, r, a, b, height: height);
          check(tester, r, a, b, height);
          longest = longest > r.stepsA + r.stepsB ? longest : r.stepsA + r.stepsB;
        }
      }
      expect(longest, greaterThan(80));
    });
  }

  testWidgets('pairs from all over the tree fit, every name on the card', (tester) async {
    final ps = g.persons;
    var cards = 0;
    for (var i = 0; i < ps.length; i += 5) {
      final a = ps[i], b = ps[(i * 37 + 11) % ps.length];
      if (a.id == b.id) continue;
      for (final r in g.kinshipReport(a.id, b.id).relations.take(2)) {
        await pumpCard(tester, r, a, b);
        check(tester, r, a, b, 956);
        cards++;
      }
    }
    expect(cards, greaterThan(60));
  });

  testWidgets('the sentence of the calculator, then the common ancestor above the two', (tester) async {
    // 5 and 4 steps under محمود; the first one's line goes up through his mother
    final a = g.byId(282)!, b = g.byId(216)!;
    final r = g.kinshipReport(282, 216).byMother.first;
    await pumpCard(tester, r, a, b);
    expect(find.text('بطاقة القرابة'), findsOneWidget);
    expect(find.text('${g.nasabOf(a.id, limit: 3)} هو'), findsOneWidget);
    expect(find.text(r.term), findsOneWidget);
    expect(find.text('بالنسبة إلى ${g.nasabOf(b.id, limit: 3)}'), findsOneWidget);
    expect(find.text('أقرب جد مشترك'), findsOneWidget);
    expect(find.text('تمرّ هذه الصلة عبر: ${r.viaWomen.map(g.nameOf).join('، ')}'), findsOneWidget);
    final at = boxes(tester);
    // down each line the generations follow one another, the first person's on the right
    for (final (path, right) in [(r.pathA, true), (r.pathB, false)]) {
      for (var i = 0; i + 1 < path.length; i++) {
        expect(at[path[i].id]!.top, greaterThan(at[path[i + 1].id]!.top));
      }
      expect(at[path.first.id]!.center.dx > at[r.common.id]!.center.dx, right);
    }
  });

  testWidgets('the sentence names no one above كعب', (tester) async {
    final kaab = g.kaab!;
    final above = g.byId(kaab.fatherId)!;
    for (final son in [kaab, ...g.kidsOf(kaab)]) {
      final r = g.kinshipReport(son.id, 4).closest!;
      await pumpCard(tester, r, son, g.byId(4)!);
      expect(find.text('${g.nasabOf(son.id, limit: son.id == kaab.id ? 1 : 2)} هو'), findsOneWidget);
      expect(find.textContaining(g.nameOf(above)), findsNothing);
    }
  });

  test('no card has a name above كعب on it, chosen or passed through', () {
    final kaab = g.kaab!, child = g.kidsOf(kaab).first;
    bool card(Genealogy g, int x, int y) =>
        hasKinshipCard(g, g.byId(x)!, g.byId(y)!, g.kinshipReport(x, y).closest!);
    expect(card(g, kaab.id, 4), isTrue);
    expect(card(g, 66, 4), isTrue);
    final above = g.ancestorsOf(kaab.id).skip(1).toList();
    expect(above.length, greaterThan(30));
    for (final p in above) {
      expect(card(g, p.id, 4), isFalse, reason: p.firstName);
      expect(card(g, 4, p.id), isFalse, reason: p.firstName);
    }
    // a brother of كعب: neither he nor the other is above, but they meet at لؤي
    final brother = Person(id: 9001, firstName: 'أخوه', fatherId: kaab.fatherId);
    final wider = Genealogy([...g.persons, brother], g.marriages);
    expect(card(wider, brother.id, child.id), isFalse);
    expect(card(wider, kaab.id, child.id), isTrue);
  });

  testWidgets('full brothers and sisters meet at their father and mother, not at a grandfather', (tester) async {
    final r = g.kinshipReport(216, 214).closest!;
    expect(r.term, 'أخت شقيقة');
    await pumpCard(tester, r, g.byId(216)!, g.byId(214)!);
    expect(find.textContaining('مشترك'), findsNothing);
    // «الأب» and «الأم»: on the two boxes, and in the legend
    expect(find.text('الأب'), findsNWidgets(2));
    expect(find.text('الأم'), findsNWidgets(2));
  });

  testWidgets('a direct line is one line down from the ancestor; برعاص carries his title', (tester) async {
    final r = g.kinshipReport(66, 4).closest!;
    await pumpCard(tester, r, g.byId(66)!, g.byId(4)!);
    expect(find.text('الأصل'), findsOneWidget);
    expect(find.text('الشخص الأول'), findsOneWidget);
    expect(find.text('الشخص الثاني'), findsNothing);
    expect(find.text('محمد برعاص'), findsOneWidget);
    expect(find.text('محمد ﷺ'), findsOneWidget);
    expect(find.text('الدرجات بينهما'), findsOneWidget);
  });

  testWidgets('husband and wife: the two alone, with no steps and no common ancestor', (tester) async {
    for (final (x, y) in [(205, 174), (174, 205)]) {
      final r = g.kinshipReport(x, y).closest!;
      expect(r.marriage, isTrue);
      await pumpCard(tester, r, g.byId(x)!, g.byId(y)!);
      check(tester, r, g.byId(x)!, g.byId(y)!, 956);
      expect(find.text('الزوج'), findsOneWidget);
      expect(find.text('الزوجة'), findsOneWidget);
      expect(find.textContaining('درجات'), findsNothing);
      final at = boxes(tester);
      expect(at[205]!.top, lessThan(at[174]!.top), reason: 'he above, whoever was chosen first');
    }
  });

  group('from the calculator', () {
    Person p(int id, String name, int? father, {Gender g = Gender.male, int? mother}) =>
        Person(id: id, firstName: name, fatherId: father, gender: g, motherId: mother);

    /// سالم and ناصر: cousins by the father, and by ناصر's mother مريم too.
    List<Person> family() => [
      p(1, 'الجد', null),
      p(2, 'علي', 1),
      p(3, 'مريم', 1, g: Gender.female),
      p(4, 'سالم', 2),
      p(5, 'حسن', 1),
      p(6, 'ناصر', 5, mother: 3),
    ];

    Future<FamilyStore> openCalculator(WidgetTester tester, {Size size = const Size(430, 2200)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = memoryStore(persons: family(), marriages: const <Marriage>[], selectedId: 4);
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('القرابة'));
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets('the button opens the card of the side chosen, and a name on it opens his family card', (tester) async {
      await openCalculator(tester);
      for (final side in ['من جهة الأم', 'من جهة الأب']) {
        await tester.tap(find.text(side));
        await tester.pumpAndSettle();
        await tester.tap(find.text('عرض بطاقة القرابة').first);
        await tester.pumpAndSettle();
        expect(find.byType(KinshipCardScreen), findsOneWidget);
        final shown = tester.widget<KinshipCardView>(find.byType(KinshipCardView));
        expect((shown.a.id, shown.b.id), (4, 6));
        expect(shown.relation.viaMother, side == 'من جهة الأم');
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('عرض بطاقة القرابة').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('card-open-5')));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyCardScreen), findsOneWidget);
      expect(find.text('أسرة حسن'), findsOneWidget);
    });

    testWidgets('no card for a person and himself', (tester) async {
      await openCalculator(tester);
      expect(find.text('عرض بطاقة القرابة'), findsWidgets);
      tester.widget<PersonField>(find.byType(PersonField).last).onChanged(4);
      await tester.pumpAndSettle();
      expect(find.textContaining('نفس الشخص', findRichText: true), findsOneWidget);
      expect(find.text('عرض بطاقة القرابة'), findsNothing);
    });

    testWidgets('a name above كعب: the calculator answers, with no card', (tester) async {
      tester.view.physicalSize = const Size(430, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        await testApp(memoryStore(persons: g.persons, marriages: g.marriages, selectedId: 66)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('القرابة'));
      await tester.pumpAndSettle();
      final button = find.text('عرض بطاقة القرابة');
      expect(button, findsWidgets);
      for (final (id, offered) in [(g.kaab!.fatherId!, false), (g.kaab!.id, true), (g.ancestorsOf(g.kaab!.id).last.id, false)]) {
        tester.widget<PersonField>(find.byType(PersonField).first).onChanged(id);
        await tester.pumpAndSettle();
        expect(find.textContaining('بالنسبة إلى', findRichText: true), findsWidgets);
        expect(button, offered ? findsWidgets : findsNothing);
      }
    });

    testWidgets('the card follows the tree: a name changed meanwhile, a person deleted', (tester) async {
      final store = await openCalculator(tester);
      await tester.tap(find.text('عرض بطاقة القرابة').first);
      await tester.pumpAndSettle();
      final top = store.genealogy.byId(1)!;
      await store.updatePerson(top, top.copyWith(firstName: 'سليمان'));
      await tester.pumpAndSettle();
      expect(find.text('سليمان'), findsOneWidget);
      expect(find.text('الجد'), findsNothing);

      await store.deletePerson(6);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(KinshipCardView), findsNothing);
      expect(find.text('هذا السجل لم يعد موجوداً (ربما تم دمجه).'), findsOneWidget);
    });

    for (final phone in const [Size(393, 852), Size(412, 915), Size(430, 932), Size(440, 956)]) {
      testWidgets('on a ${phone.width.toInt()}×${phone.height.toInt()} phone the card spans the screen', (tester) async {
        await openCalculator(tester, size: phone);
        final store = tester.element(find.text('حاسبة صلة القرابة'));
        final gg = Genealogy(family(), const []);
        openKinshipCard(store, 4, 6, gg.kinshipReport(4, 6).closest!);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(KinshipCardView));
        expect(card.width, closeTo(phone.width, 1.5));
        expect(card.left, closeTo(0, 1));
        expect(find.text('مشاركة الصورة').hitTestable(), findsOneWidget);
      });
    }

    testWidgets('«مشاركة الصورة» hands a 1320 × 2868 PNG to the share sheet, and says so when it fails', (tester) async {
      final share = FakeShare();
      final real = SharePlatform.instance;
      SharePlatform.instance = share;
      addTearDown(() => SharePlatform.instance = real);
      await openCalculator(tester, size: const Size(393, 852));
      final ctx = tester.element(find.text('حاسبة صلة القرابة'));
      openKinshipCard(ctx, 4, 6, Genealogy(family(), const []).kinshipReport(4, 6).closest!);
      await tester.pumpAndSettle();

      Future<void> press(bool Function() done) async {
        await tester.tap(find.text('مشاركة الصورة'));
        // Turning the card into an image runs outside the test's fake clock.
        for (var i = 0; i < 100 && !done(); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        }
        await tester.pump();
      }

      await press(() => share.shared != null);
      expect(share.shared!.fileNameOverrides, ['nasab-kinship-4-6.png']);
      final file = share.shared!.files!.single;
      expect(file.mimeType, 'image/png');
      final bytes = (await tester.runAsync(file.readAsBytes))!;
      // PNG header: width and height, big-endian, at bytes 16 and 20.
      int be(int at) => (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3];
      expect((be(16), be(20)), (1320, 2868));
      await tester.pumpAndSettle();
      expect(find.byType(KinshipCardView), findsOneWidget, reason: 'the off-screen copy is gone');

      share.fails = true;
      final toast = find.text('تعذّرت مشاركة الصورة. حاول مرة أخرى.');
      await press(() => toast.evaluate().isNotEmpty);
      expect(toast, findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
