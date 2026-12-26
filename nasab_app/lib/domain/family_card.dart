import '../models/marriage.dart';
import '../models/person.dart';
import 'genealogy.dart';

/// A wife who is a daughter of the family: her own record hangs in the tree.
/// The card shows her by her own name, with the family's emblem in its
/// medallion (owner, 2026-12-26): the name written in the marriage carries her
/// whole lineage («مرزوقة بنت عبدالرسول محمود المبروك محمود الشوبكي») and made
/// the box's letters tiny. A tap on her box still opens her record.
bool isFamilyDaughter(Person? p) =>
    p != null && p.gender == Gender.female && (p.fatherId != null || p.motherId != null);

/// A wife from outside the family, tapped on a card: her marriage, her record
/// when she has one, and the name the card gave her. What is written about her
/// opens in a screen of its own (owner, 2026-12-26).
typedef WifeRef = ({Marriage? marriage, Person? record, String name});

/// The mother a card draws beside the father (owner, 2026-12-26: «أسرة المبروك
/// والده محمود يفترض تعرض زوجة محمود والتي هي أم المبروك وهكذا لكل الفروع
/// والأصول»): the wife his marriage names, with her record when she has one.
/// Null when no mother is recorded.
WifeRef? motherOnCard(Genealogy g, Person child) {
  final marriage = g.marriageById(child.marriageId);
  final record = g.motherOf(child);
  final name = marriage?.wifeName ?? record?.firstName ?? '';
  return name.isEmpty ? null : (marriage: marriage, record: record, name: name);
}

/// One wife (or husband, when the chosen person is a woman) with the children
/// of that marriage, split into sons and daughters. [spouseName] is null for
/// the children not recorded under any marriage.
class FamilyBranch {
  const FamilyBranch({
    required this.spouseName,
    required this.sons,
    required this.daughters,
    this.marriage,
    this.spouse,
  });

  final String? spouseName;
  final Marriage? marriage;

  /// The spouse's own record, when the tree has one.
  final Person? spouse;
  final List<Person> sons;
  final List<Person> daughters;

  bool get unclassified => spouseName == null;
  int get childCount => sons.length + daughters.length;

  /// A wife who is a daughter of the family ([isFamilyDaughter]).
  bool get fromFamily => isFamilyDaughter(spouse);

  /// The name the card shows: hers alone for a daughter of the family.
  String? get shownSpouseName => fromFamily ? spouse!.firstName : spouseName;
}

/// The first generation of one person, as the family card draws it: the person,
/// every spouse in marriage order, and each spouse's children. Grandchildren are
/// never included. Names only: the card is an image meant to be shared.
class FamilyCard {
  const FamilyCard({required this.main, required this.branches});

  final Person main;
  final List<FamilyBranch> branches;

  bool get mainIsFemale => main.gender == Gender.female;
  int get spouseCount => branches.where((b) => !b.unclassified).length;
  int get sonCount => branches.fold(0, (n, b) => n + b.sons.length);
  int get daughterCount => branches.fold(0, (n, b) => n + b.daughters.length);

  /// The heading of the children recorded under no marriage (the app's wording).
  static const unclassifiedTitle = 'ذرية غير مصنفة ببطن';

  static FamilyCard of(Genealogy g, Person p) {
    final seen = <int>{};
    final branches = <FamilyBranch>[];

    FamilyBranch branch(String? name, List<Person> kids, {Marriage? m, Person? spouse}) {
      final mine = kids.where((k) => seen.add(k.id)).toList();
      return FamilyBranch(
        spouseName: name,
        marriage: m,
        spouse: spouse,
        sons: mine.where((k) => k.gender != Gender.female).toList(),
        daughters: mine.where((k) => k.gender == Gender.female).toList(),
      );
    }

    if (p.gender == Gender.female) {
      for (final m in g.marriagesOfWife(p.id)) {
        final husband = g.byId(m.husbandId);
        branches.add(branch(
          husband == null ? '' : g.nameOf(husband),
          g.childrenOfMarriage(m),
          m: m,
          spouse: husband,
        ));
      }
      // Children entered under their mother alone (no father recorded).
      final rest = g.kidsOf(p).where((k) => !seen.contains(k.id)).toList();
      if (rest.isNotEmpty) branches.add(branch(null, rest));
    } else {
      final kids = g.childrenOf(p.id);
      final marriages = g.marriagesOf(p.id);
      for (final m in marriages) {
        branches.add(branch(
          m.wifeName,
          kids.where((k) => k.marriageId == m.id).toList(),
          m: m,
          spouse: g.byId(m.wifeId),
        ));
      }
      final rest = kids.where((k) => !seen.contains(k.id)).toList();
      if (rest.isNotEmpty) branches.add(branch(null, rest));
    }
    return FamilyCard(main: p, branches: branches);
  }
}

extension FamilyCardPeople on FamilyCard {
  /// Everyone drawn on the card, each once: the main person, the spouses
  /// that have their own record, then the children branch by branch.
  List<Person> get people {
    final seen = <int>{};
    return [
      main,
      for (final b in branches) ...[if (b.spouse != null) b.spouse!, ...b.sons, ...b.daughters],
    ].where((p) => seen.add(p.id)).toList();
  }
}

/// Who may be marked alive or deceased (owner's orders, 2026-12-07): the whole
/// line above الشوبكي (130) and عبدالمولى بن عبدالمولى (129) is deceased,
/// fixed; the choice is offered for those two, everyone under them at every
/// level, and a wife married into them. Everyone else in the tree is
/// historical and stays deceased. (The first order named محمود بن الشوبكي, 132;
/// the second widened it to all of الشوبكي's line: «جميع من تحت هذه الأسماء».)
abstract final class LivingBranches {
  /// الشوبكي and عبدالمولى بن عبدالمولى (sons of عبدالمولى, 128); a test pins
  /// these ids to those names, so a renumbered tree fails loudly.
  static const roots = {129, 130};

  static bool canChoose(Genealogy g, int id) {
    // With the ids above a ceiling the account does not see (lineIdsOf).
    bool under(int x) => g.lineIdsOf(x).any(roots.contains);
    return under(id) || g.marriagesOfWife(id).any((m) => under(m.husbandId));
  }
}

/// The chain under the card's title (owner, 2026-12-07: «لا ترتقي المسميات في
/// البطاقة إلى أكثر من عبدالمولى والشوبكي»). Someone of الشوبكي's line (130)
/// ends at الشوبكي; someone of the line of عبدالمولى بن عبدالمولى (129) ends at
/// «عبدالمولى عبدالمولى» (129, then his father 128). Anyone else: the first
/// seven names, and none above كعب (owner, 2026-12-19). The person page keeps
/// the full chain.
abstract final class CardNasab {
  /// A line's head → the last ancestor the card names.
  static const stops = {130: 130, 129: 128};
  static const otherLimit = 7;

  static String of(Genealogy g, Person p) {
    final chain = g.ancestorsOf(p.id);
    for (var i = 0; i < chain.length; i++) {
      final end = stops[chain[i].id];
      if (end == null) continue;
      final j = chain.indexWhere((a) => a.id == end, i);
      if (j >= 0) return g.nasabOf(p.id, limit: j + 1);
    }
    return g.shownNasabOf(p.id, limit: otherLimit);
  }
}

/// One generation of the upward card: the person on the line, and the
/// brothers (for the person himself, and for a woman on the line, the brothers
/// and sisters). [partnerName] stands beside: the other parent of the next
/// person on the line (his mother beside his father; علي beside فاطمة).
class AncestryLevel {
  const AncestryLevel({required this.person, required this.siblings, this.partner, this.partnerName, this.partnerMarriage});
  final Person person;
  final List<Person> siblings;
  final Person? partner;
  final String? partnerName;

  /// The marriage his mother stands in, beside his father.
  final Marriage? partnerMarriage;

  /// His mother is a daughter of the family ([isFamilyDaughter]).
  bool get partnerFromFamily => isFamilyDaughter(partner);

  /// The name the card shows beside him: hers alone for a daughter of the family.
  String? get shownPartnerName => partnerName == null || !partnerFromFamily ? partnerName : partner!.firstName;
}

/// The upward card (owner, 2026-12-10: «بطاقة لأعلى … من والده وأمه وإخوته
/// وجده وأعمامه إلى أن يصل إلى محمد برعاص»): from محمد الملقب برعاص down to
/// the person, one generation per row, each with his brothers (the uncles and
/// great-uncles of the person); the person's own row shows his brothers and
/// sisters. Beside every father stands the mother of the next on the line, where
/// she is recorded (owner, 2026-12-26; before, only the person's own mother).
///
/// برعاص himself, and the men of his line above him, go up to رسول الله ﷺ
/// instead (owner, 2026-12-10: «عرض نسب محمد برعاص لأعلى إلى رسول الله صلى
/// الله عليه وسلم»), through فاطمة الزهراء with علي beside her.
class AncestryCard {
  const AncestryCard({
    required this.main,
    required this.levels,
    this.lineOnly = false,
    this.toProphet = false,
  });

  /// The names of the line alone, one under the other ([bare]).
  final bool lineOnly;

  /// The line ends at رسول الله ﷺ, not at برعاص.
  final bool toProphet;

  final Person main;

  /// From the top of the line (first) down to [main] (last).
  final List<AncestryLevel> levels;

  AncestryLevel? get _parentRow => levels.length >= 2 ? levels[levels.length - 2] : null;

  /// The other parent, beside the one on the line: his mother (her record when
  /// the tree has one, else the name of the marriage he was born of).
  Person? get mother => _parentRow?.partner;
  String? get motherName => _parentRow?.partnerName;

  /// How the card names her: her own name alone when she is a daughter of the family.
  String? get shownMotherName => _parentRow?.shownPartnerName;

  int get generations => levels.length - 1;

  /// The line alone (owner, 2026-12-10: «بدون تفاصيل … اسم الشخص واسم أبيه
  /// وجده إلى برعاص بدون فروع»): no brothers, no mother.
  AncestryCard get bare => AncestryCard(
    main: main,
    levels: [for (final l in levels) AncestryLevel(person: l.person, siblings: const [])],
    lineOnly: true,
    toProphet: toProphet,
  );

  /// Null when [p] is neither a descendant of محمد الملقب برعاص nor برعاص or
  /// one of the men of his line up to the Prophet ﷺ.
  static AncestryCard? of(Genealogy g, Person p) {
    final top = g.baras;
    if (top == null) return null;
    final chain = g.ancestorsOf(p.id);
    final i = chain.indexWhere((a) => a.id == top.id);
    if (i > 0) return _build(g, p, chain.sublist(0, i + 1).reversed.toList(), toProphet: false);
    // برعاص and the line above him: up to the Prophet ﷺ.
    final path = g.pathToProphet(top);
    if (path == null) return null;
    final line = [for (final (x, _) in path.reversed) x, top];
    final j = line.indexWhere((x) => x.id == p.id);
    if (j <= 0) return null;
    return _build(g, p, line.sublist(0, j + 1), toProphet: true);
  }

  /// [line] runs from the top down to [p].
  static AncestryCard _build(Genealogy g, Person p, List<Person> line, {required bool toProphet}) {
    final levels = <AncestryLevel>[];
    for (var n = 0; n < line.length; n++) {
      final x = line[n];
      final parent = n == 0 ? null : line[n - 1];
      final siblings = parent == null
          ? const <Person>[]
          : [
              for (final k in g.kidsOf(parent))
                if (k.id != x.id && (x.id == p.id || x.gender == Gender.female || k.gender != Gender.female)) k,
            ];
      // Beside him: the other parent of the next one on the line.
      Person? partner;
      String? partnerName;
      Marriage? partnerMarriage;
      if (n + 1 < line.length) {
        final next = line[n + 1];
        final marriage = g.marriageById(next.marriageId);
        if (x.gender == Gender.female) {
          // A woman on the line (فاطمة): her husband, the father.
          partner = g.byId(next.fatherId) ?? g.byId(marriage?.husbandId);
          partnerName = partner == null ? null : g.nameOf(partner);
        } else {
          // Every father on the line: the mother of the next one beside him.
          final mother = motherOnCard(g, next);
          partner = mother?.record;
          partnerName = mother?.name;
          partnerMarriage = mother?.marriage;
        }
        if ((partnerName ?? '').isEmpty) partnerName = null;
      }
      levels.add(AncestryLevel(
        person: x,
        siblings: siblings,
        partner: partner,
        partnerName: partnerName,
        partnerMarriage: partnerMarriage,
      ));
    }
    return AncestryCard(main: p, levels: levels, toProphet: toProphet);
  }
}
