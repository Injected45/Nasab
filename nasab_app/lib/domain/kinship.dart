import '../models/person.dart';
import 'genealogy.dart';

/// One way in which two people are related, through one lowest common ancestor.
class Relationship {
  const Relationship({
    required this.term,
    required this.common,
    required this.pathA,
    required this.pathB,
    required this.motherA,
    required this.motherB,
    this.viaWomen = const [],
    this.spouse,
    this.marriage = false,
  });

  /// What the first person is to the second («ابن عم الأب»، «خالة»، «سبط» ...).
  final String term;

  /// The lowest common ancestor (or the ancestor himself in a direct line).
  final Person common;

  /// From the first person up to [common] (both inclusive); likewise [pathB].
  final List<Person> pathA;
  final List<Person> pathB;

  /// [motherA]`[i]` is true when the step `pathA[i] → pathA[i + 1]` goes through
  /// the mother rather than the father; likewise [motherB].
  final List<bool> motherA;
  final List<bool> motherB;

  /// Women the line passes through on the way (not the two persons themselves).
  final List<Person> viaWomen;

  /// The wife (or husband) of [common] when the same relationship also runs
  /// through her: full brothers share both parents, so both are common ancestors.
  final Person? spouse;

  /// True for the tie of marriage itself (husband and wife); it has no common
  /// ancestor and no routes.
  final bool marriage;

  Relationship withSpouse(Person p) => Relationship(
    term: term,
    common: common,
    pathA: pathA,
    pathB: pathB,
    motherA: motherA,
    motherB: motherB,
    viaWomen: viaWomen,
    spouse: p,
  );

  /// True when a step of either route goes through a mother (a tie «من جهة الأم»);
  /// false when both routes run through fathers only («من جهة الأب»).
  bool get viaMother => !marriage && (motherA.any((m) => m) || motherB.any((m) => m));

  int get stepsA => motherA.length;
  int get stepsB => motherB.length;

  /// True when one of the two is an ancestor of the other.
  bool get direct => !marriage && (stepsA == 0 || stepsB == 0);
}

/// Every relationship found between two people, closest first.
class KinshipReport {
  const KinshipReport(this.a, this.b, this.relations);
  final Person a;
  final Person b;
  final List<Relationship> relations;

  Relationship? get closest => relations.isEmpty ? null : relations.first;

  /// Blood ties that run through fathers only / through at least one mother.
  List<Relationship> get byFather =>
      relations.where((r) => !r.marriage && !r.viaMother).toList();
  List<Relationship> get byMother =>
      relations.where((r) => r.viaMother).toList();

  /// True when the two are related both ways, so the user may choose the side.
  bool get hasBothSides => byFather.isNotEmpty && byMother.isNotEmpty;

  /// The closest tie of blood (leaving the marriage tie aside).
  Relationship? get closestByBlood =>
      relations.where((r) => !r.marriage).firstOrNull;
}

class _Path {
  _Path(this.nodes, this.mothers);
  final List<Person> nodes; // from the person up to the ancestor
  final List<bool>
  mothers; // mothers[i]: nodes[i] → nodes[i + 1] is via the mother
  int get steps => mothers.length;
}

/// Works out how two people are related, from the fathers *and* the mothers
/// recorded in the tree.
///
/// How it decides, so the result can be trusted:
///  * it takes every common ancestor and every pair of routes up to him, through
///    fathers and recorded mothers, that meet only at him (two routes that share
///    a person are the same line, counted once at the lower ancestor);
///  * each route pair becomes one relationship; the word for it follows from the
///    number of steps on each side and from whether each step is a father or a
///    mother (so uncle / maternal uncle / aunt, cousin by each kind of uncle or
///    aunt, nephew by a brother or a sister, grandson by a son or a daughter);
///  * a relation that has no ordinary Arabic word is described exactly instead of
///    guessed (for example «من الذرية (الجيل 44) عن طريق ابنته فاطمة»).
class KinshipEngine {
  KinshipEngine(this.g);
  final Genealogy g;
  final _strict = <int, Set<int>>{};

  Person? _mother(Person p) => g.motherOf(p);

  List<(Person, bool)> _parents(Person p) {
    final father = g.byId(p.fatherId);
    final mother = _mother(p);
    return [
      if (father != null) (father, false),
      if (mother != null && mother.id != father?.id) (mother, true),
    ];
  }

  /// Everyone above [id] (fathers and recorded mothers), not counting himself.
  Set<int> _ancestors(int id) => _strict.putIfAbsent(id, () {
    final out = <int>{};
    final stack = [id];
    while (stack.isNotEmpty) {
      final p = g.byId(stack.removeLast());
      if (p == null) continue;
      for (final (par, _) in _parents(p)) {
        if (par.id != id && out.add(par.id)) stack.add(par.id);
      }
    }
    return out;
  });

  /// All routes from [from] up to [to] that stay below [to].
  List<_Path> _paths(Person from, Person to) {
    final results = <_Path>[];
    void walk(Person cur, List<Person> nodes, List<bool> mothers) {
      if (results.length >= 24) return;
      if (cur.id == to.id) {
        results.add(_Path(List.of(nodes), List.of(mothers)));
        return;
      }
      for (final (par, viaMother) in _parents(cur)) {
        if (par.id != to.id && !_ancestors(par.id).contains(to.id)) continue;
        if (nodes.any((n) => n.id == par.id)) continue;
        nodes.add(par);
        mothers.add(viaMother);
        walk(par, nodes, mothers);
        nodes.removeLast();
        mothers.removeLast();
      }
    }

    walk(from, [from], []);
    return results;
  }

  KinshipReport report(Person a, Person b) {
    if (a.id == b.id) {
      return KinshipReport(a, b, [
        Relationship(
          term: 'نفس الشخص',
          common: a,
          pathA: [a],
          pathB: [a],
          motherA: const [],
          motherB: const [],
        ),
      ]);
    }
    final ancA = {..._ancestors(a.id), a.id};
    final ancB = {..._ancestors(b.id), b.id};
    final common = ancA.intersection(ancB);
    final found = <Relationship>[];
    final seen = <String>{};
    for (final xid in common) {
      final x = g.byId(xid)!;
      for (final pa in _paths(a, x)) {
        for (final pb in _paths(b, x)) {
          // two genuinely different routes: they meet only at the ancestor himself
          final onA = {
            for (final n in pa.nodes)
              if (n.id != xid) n.id,
          };
          if (pb.nodes.any((n) => n.id != xid && onA.contains(n.id))) continue;
          // When each route goes through an ancestor of the *other* person (a full
          // brother's father on one side, his mother on the other) the tie belongs to
          // those two ancestors, and is already counted through them.
          bool crosses(_Path p, Set<int> otherAncestors) => p.nodes
              .skip(1)
              .any((n) => n.id != xid && otherAncestors.contains(n.id));
          if (crosses(pa, ancB) && crosses(pb, ancA)) continue;
          final term = _describe(a, b, pa, pb);
          final women = _women(pa, pb);
          // two routes with the same word but through different women stay separate
          if (!seen.add('$term|$xid|${women.map((w) => w.id).join(",")}')) {
            continue;
          }
          found.add(
            Relationship(
              term: term,
              common: x,
              pathA: pa.nodes,
              pathB: pb.nodes,
              motherA: pa.mothers,
              motherB: pb.mothers,
              viaWomen: women,
            ),
          );
        }
      }
    }
    // The same relationship through a couple (the grandfather and the grandmother)
    // is one relationship, not two.
    final merged = <Relationship>[];
    for (final r in found) {
      final i = merged.indexWhere(
        (m) =>
            m.term == r.term &&
            _sameWomen(m, r) &&
            m.stepsA == r.stepsA &&
            m.stepsB == r.stepsB &&
            _married(m.common, r.common),
      );
      if (i < 0) {
        merged.add(r);
        continue;
      }
      final m = merged[i];
      // keep the husband as the common ancestor, the wife as his spouse
      final husbandFirst = m.common.gender == Gender.male;
      merged[i] = husbandFirst
          ? m.withSpouse(r.common)
          : r.withSpouse(m.common);
    }
    found
      ..clear()
      ..addAll(merged);
    found.sort((p, q) {
      final c = (p.stepsA + p.stepsB).compareTo(q.stepsA + q.stepsB);
      return c != 0 ? c : p.term.compareTo(q.term);
    });
    // Husband and wife: said first, whatever blood tie they also have.
    final wed = g.marriages
        .where(
          (m) =>
              (m.husbandId == a.id && m.wifeId == b.id) ||
              (m.husbandId == b.id && m.wifeId == a.id),
        )
        .firstOrNull;
    if (wed != null) {
      found.insert(
        0,
        Relationship(
          term: wed.husbandId == a.id ? 'زوج' : 'زوجة',
          common: g.byId(wed.husbandId)!,
          pathA: [a],
          pathB: [b],
          motherA: const [],
          motherB: const [],
          marriage: true,
        ),
      );
    }
    return KinshipReport(a, b, found);
  }

  bool _sameWomen(Relationship m, Relationship r) =>
      m.viaWomen.map((w) => w.id).join(',') ==
      r.viaWomen.map((w) => w.id).join(',');

  bool _married(Person x, Person y) => g.marriages.any(
    (m) =>
        (m.husbandId == x.id && m.wifeId == y.id) ||
        (m.husbandId == y.id && m.wifeId == x.id),
  );

  /// The women on the route, between the two persons and the ancestor.
  List<Person> _women(_Path pa, _Path pb) {
    final out = <Person>[];
    for (final p in [pa, pb]) {
      for (var j = 1; j < p.steps; j++) {
        // nodes[j] is reached through the mother when mothers[j - 1] is true
        if (p.mothers[j - 1] && !out.any((w) => w.id == p.nodes[j].id)) {
          out.add(p.nodes[j]);
        }
      }
    }
    return out;
  }

  String _describe(Person a, Person b, _Path pa, _Path pb) {
    if (pa.steps == 0 && pb.steps == 0) return 'نفس الشخص';
    if (pa.steps == 0) return _ancestorTerm(pb);
    if (pb.steps == 0) return _descendantTerm(a, pa);
    return _collateral(a, b, pa, pb);
  }

  // ---- direct line --------------------------------------------------------

  /// What an ancestor is to the person whose route [pb] leads up to him.
  String _ancestorTerm(_Path pb) {
    final m = pb.mothers;
    final b = pb.steps;
    bool male(int j) => !m[j - 1]; // sex of the j-th ancestor
    if (b == 1) return male(1) ? 'أب' : 'أم';
    if (b == 2) {
      if (male(1) && male(2)) return 'جد (أبو الأب)';
      if (male(1)) return 'جدة (أم الأب)';
      if (male(2)) return 'جد (أبو الأم)';
      return 'جدة (أم الأم)';
    }
    final head = male(b) ? 'جد' : 'جدة';
    if (b <= 4) {
      final chain = [
        for (var j = b; j >= 1; j--)
          if (j == b)
            (male(j) ? 'أبو' : 'أم')
          else if (j == 1)
            (male(j) ? 'أبيه' : 'أمه')
          else
            (male(j) ? 'أبي' : 'أم'),
      ].join(' ');
      return '$head ($chain)';
    }
    final side = m[0] ? 'من جهة الأم' : 'من جهة الأب';
    return male(b) ? 'جد أعلى (الجيل $b $side)' : 'جدة عليا (الجيل $b $side)';
  }

  /// What a descendant is to the ancestor at the end of [pa].
  String _descendantTerm(Person a, _Path pa) {
    final n = pa.steps;
    final aMale = a.gender == Gender.male;
    if (n == 1) return aMale ? 'ابن' : 'بنت';
    if (n == 2) {
      final viaSon =
          !pa.mothers[0]; // A's parent is male → he is the ancestor's son
      if (aMale) return viaSon ? 'حفيد (ابن ابنه)' : 'سبط (ابن ابنته)';
      return viaSon ? 'حفيدة (بنت ابنه)' : 'سبطة (بنت ابنته)';
    }
    final child = pa.nodes[n - 1];
    final childIsSon = !pa.mothers[n - 2];
    return 'من الذرية (الجيل $n) عن طريق ${childIsSon ? 'ابنه' : 'ابنته'} ${g.nameOf(child)}';
  }

  // ---- collateral ---------------------------------------------------------

  static String _generations(int n) => switch (n) {
    1 => 'جيل واحد',
    2 => 'جيلين',
    <= 10 => '$n أجيال',
    _ => '$n جيلًا',
  };

  /// The noun for the ancestor [j] steps above the second person.
  String _ancestorLabel(_Path pb, int j) {
    final m = pb.mothers;
    if (j == 1) return m[0] ? 'الأم' : 'الأب';
    if (j == 2) {
      final side = m[0] ? 'لأم' : 'لأب';
      return '${!m[1] ? 'الجد' : 'الجدة'} $side';
    }
    final name = g.nameOf(pb.nodes[j]);
    return !m[j - 1]
        ? 'الجد الأعلى $name (الجيل $j)'
        : 'الجدة العليا $name (الجيل $j)';
  }

  String _siblingTerm(Person x, Person y, bool male) {
    final sharedFather = x.fatherId != null && x.fatherId == y.fatherId;
    final mx = _mother(x);
    final my = _mother(y);
    final sameMarriage = x.marriageId != null && x.marriageId == y.marriageId;
    final sharedMother =
        sameMarriage || (mx != null && my != null && mx.id == my.id);
    final noun = male ? 'أخ' : 'أخت';
    if (sharedFather && sharedMother) return male ? 'أخ شقيق' : 'أخت شقيقة';
    if (sharedFather) {
      final differ =
          x.marriageId != null &&
          y.marriageId != null &&
          x.marriageId != y.marriageId;
      return differ ? '$noun لأب' : '$noun (من جهة الأب، والأم غير مسجَّلة)';
    }
    if (sharedMother) {
      final differ =
          x.fatherId != null && y.fatherId != null && x.fatherId != y.fatherId;
      return differ ? '$noun لأم' : '$noun (من جهة الأم)';
    }
    return noun;
  }

  /// Two people who are neither in a direct line. Reads from the first person
  /// up: «ابن» for each generation, then the brother / uncle-or-aunt (paternal
  /// or maternal) of the second person's line.
  String _collateral(Person a, Person b, _Path pa, _Path pb) {
    final na = pa.steps;
    final nb = pb.steps;
    bool nodeMale(int j) =>
        j == 0 ? a.gender == Gender.male : !pa.mothers[j - 1];

    final top = na - 1; // the node right below the common ancestor
    final topMale = nodeMale(top);
    final String base;
    if (nb == 1) {
      base = top == 0
          ? _siblingTerm(pa.nodes[0], b, topMale)
          : (topMale ? 'أخ' : 'أخت');
    } else {
      final paternal = !pb.mothers[nb - 2];
      final family = topMale
          ? (paternal ? 'عم' : 'خال')
          : (paternal ? 'عمة' : 'خالة');
      base = nb == 2 ? family : '$family ${_ancestorLabel(pb, nb - 2)}';
    }
    if (top == 0) return base;
    if (top <= 3) {
      final sons = [for (var j = 0; j < top; j++) nodeMale(j) ? 'ابن' : 'بنت'];
      return '${sons.join(' ')} $base';
    }
    return 'من ذرية $base — ${g.nameOf(pa.nodes[top])} (بفارق ${_generations(top)})';
  }
}
