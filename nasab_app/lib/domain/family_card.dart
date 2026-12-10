import '../models/marriage.dart';
import '../models/person.dart';
import 'genealogy.dart';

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
    bool under(int x) => g.ancestorsOf(x).any((a) => roots.contains(a.id));
    return under(id) || g.marriagesOfWife(id).any((m) => under(m.husbandId));
  }
}

/// The chain under the card's title (owner, 2026-12-07: «لا ترتقي المسميات في
/// البطاقة إلى أكثر من عبدالمولى والشوبكي»). Someone of الشوبكي's line (130)
/// ends at الشوبكي; someone of the line of عبدالمولى بن عبدالمولى (129) ends at
/// «عبدالمولى عبدالمولى» (129, then his father 128). Anyone else: the first
/// seven names, as before. The person page keeps the full chain.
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
    return g.nasabOf(p.id, limit: otherLimit);
  }
}

/// One generation of the upward card: the man on the line, and his brothers
/// (for the person himself, his brothers and sisters).
class AncestryLevel {
  const AncestryLevel({required this.person, required this.siblings});
  final Person person;
  final List<Person> siblings;
}

/// The upward card (owner, 2026-12-10: «بطاقة لأعلى … من والده وأمه وإخوته
/// وجده وأعمامه إلى أن يصل إلى محمد برعاص»): from محمد الملقب برعاص down to
/// the person, one generation per row, each with his brothers (the uncles and
/// great-uncles of the person); the person's own row shows his brothers and
/// sisters, and his mother stands beside his father.
class AncestryCard {
  const AncestryCard({
    required this.main,
    required this.levels,
    this.mother,
    this.motherName,
    this.lineOnly = false,
  });

  /// The names of the line alone, one under the other ([bare]).
  final bool lineOnly;

  final Person main;

  /// From برعاص (first) down to [main] (last).
  final List<AncestryLevel> levels;

  /// The mother: her record when the tree has one, else the name of the
  /// marriage he was born of.
  final Person? mother;
  final String? motherName;

  int get generations => levels.length - 1;

  /// The line alone (owner, 2026-12-10: «بدون تفاصيل … اسم الشخص واسم أبيه
  /// وجده إلى برعاص بدون فروع»): no brothers, no mother.
  AncestryCard get bare => AncestryCard(
    main: main,
    levels: [for (final l in levels) AncestryLevel(person: l.person, siblings: const [])],
    lineOnly: true,
  );

  /// Null when [p] is not a descendant of محمد الملقب برعاص (or is he himself).
  static AncestryCard? of(Genealogy g, Person p) {
    final top = g.persons.where((x) => x.nickname == 'برعاص').firstOrNull;
    if (top == null) return null;
    final chain = g.ancestorsOf(p.id);
    final i = chain.indexWhere((a) => a.id == top.id);
    if (i <= 0) return null;
    final line = chain.sublist(0, i + 1).reversed.toList();
    final levels = <AncestryLevel>[];
    for (final x in line) {
      final parent = x.id == top.id ? null : g.byId(x.fatherId ?? x.motherId);
      final siblings = parent == null
          ? const <Person>[]
          : [
              for (final k in g.kidsOf(parent))
                if (k.id != x.id && (x.id == p.id || k.gender != Gender.female)) k,
            ];
      levels.add(AncestryLevel(person: x, siblings: siblings));
    }
    final mother = g.motherOf(p);
    return AncestryCard(
      main: p,
      levels: levels,
      mother: mother,
      // The marriage's wife name is the full one («كاملة يونس فضيل …»).
      motherName: g.marriageById(p.marriageId)?.wifeName ?? mother?.firstName,
    );
  }
}
