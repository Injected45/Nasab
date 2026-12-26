import 'dart:math' as math;

import 'arabic_normalizer.dart';
import '../models/marriage.dart';
import '../models/person.dart';
import '../models/tree_scope.dart';
import 'kinship.dart';

/// Written after the name of the Prophet (صلى الله عليه وسلم).
const kSalla = 'ﷺ';

class BatnGroup {
  const BatnGroup({
    required this.marriage,
    required this.title,
    required this.children,
  });
  final Marriage? marriage;
  final String title;
  final List<Person> children;
}

class KinshipResult {
  const KinshipResult({
    required this.common,
    required this.stepsA,
    required this.stepsB,
    required this.relationAr,
    required this.pathA,
    required this.pathB,
  });

  final Person common;
  final int stepsA;
  final int stepsB;

  /// What person A is to person B, in Arabic.
  final String relationAr;

  /// From A (inclusive) up to the common ancestor (inclusive).
  final List<Person> pathA;
  final List<Person> pathB;
}

/// Pure, read-only queries over a set of persons and marriages.
class Genealogy {
  /// [aliases]: ids that a record saved offline carried until the server gave
  /// it its own. A screen opened before that still finds its person.
  Genealogy(List<Person> persons, List<Marriage> marriages, {Map<int, int> aliases = const {}, this.scope})
    : _aliases = aliases,
      persons = List.unmodifiable(persons),
      marriages = List.unmodifiable(marriages),
      _byId = {for (final p in persons) p.id: p},
      _marriageById = {for (final m in marriages) m.id: m};

  final List<Person> persons;
  final List<Marriage> marriages;
  final Map<int, Person> _byId;
  final Map<int, Marriage> _marriageById;
  final Map<int, int> _aliases;

  /// The part of the tree the account sees (null: all of it). Its ceiling
  /// stands first in the line here; [scope] tells what lies above it.
  final TreeScopeInfo? scope;

  Person? byId(int? id) => id == null ? null : _byId[id] ?? _byId[_aliases[id]];
  Marriage? marriageById(int? id) => id == null ? null : _marriageById[id] ?? _marriageById[_aliases[id]];

  List<Person> ancestorsOf(int id) {
    final chain = <Person>[];
    final seen = <int>{};
    var curr = byId(id);
    while (curr != null && seen.add(curr.id)) {
      chain.add(curr);
      // the nasab runs through the father; a child recorded under his mother
      // alone (no father in the tree) continues through her
      curr = curr.fatherId != null ? byId(curr.fatherId) : byId(curr.motherId);
    }
    return chain;
  }

  /// The Prophet ﷺ (see [isProphet]). Null when he is not in the tree.
  late final Person? prophet = persons.where(isProphet).firstOrNull;

  /// محمد الملقب برعاص. Null when he is not in the tree.
  late final Person? baras = persons.where((p) => p.nickname == 'برعاص').firstOrNull;

  /// كعب بن لؤي: where the app starts the line (owner, 2026-12-19). The names
  /// above him stay recorded; the tree page and the written nasab leave them
  /// out. Null when he is not in the tree.
  late final Person? kaab = persons
          .where((p) => p.firstName == 'كعب' && byId(p.fatherId)?.firstName == 'لؤي')
          .firstOrNull ??
      // The ceiling of an account that sees up to him: his father is not here.
      switch (scope) {
        TreeScopeInfo(throughKaab: true, topDepth: 0, :final topId) => byId(topId),
        _ => null,
      };

  /// Whether the line of [id] ends at the ceiling of [scope] (the names above
  /// it are not on this device).
  bool _endsAtCeiling(List<Person> chain) => scope?.topId != null && chain.isNotEmpty && chain.last.id == scope!.topId;

  /// The ids of [id]'s line upwards, with those above the ceiling that the
  /// server named by id alone: for questions about the line, never for showing.
  List<int> lineIdsOf(int id) {
    final chain = ancestorsOf(id);
    return [for (final p in chain) p.id, if (_endsAtCeiling(chain)) ...scope!.above];
  }

  /// Whether the generation of [id] is counted from كعب (else from the first of
  /// his line).
  bool countsFromKaab(int id) {
    final chain = ancestorsUpToKaab(id);
    if (chain.isEmpty) return false;
    if (chain.last.id == kaab?.id) return id != kaab!.id;
    return _endsAtCeiling(chain) && scope!.throughKaab;
  }

  /// [ancestorsOf] cut at كعب, for showing a line. A line that does not pass
  /// through him (an in-law's, or a name above him) is given whole.
  List<Person> ancestorsUpToKaab(int id) {
    final chain = ancestorsOf(id);
    final at = chain.indexWhere((p) => p.id == kaab?.id);
    return at < 0 ? chain : chain.sublist(0, at + 1);
  }

  /// Where the branches page begins: كعب in the place of the first ancestor
  /// above him, then everyone else with no father in the tree.
  List<Person> get shownRoots {
    final k = kaab;
    final first = k == null ? null : ancestorsOf(k.id).last;
    final roots = persons.where((p) => byId(p.fatherId) == null).toList()..sort((a, b) => a.id.compareTo(b.id));
    return [?k, ...roots.where((r) => r.id != first?.id)];
  }

  /// How many generations [id] is below كعب (or below the first name of a line
  /// that does not pass through him).
  int generationDepth(int id) {
    final chain = ancestorsUpToKaab(id);
    if (chain.isEmpty) return 0;
    // Below a ceiling, the generations above it count as on the whole tree.
    return chain.length - 1 + (_endsAtCeiling(chain) ? scope!.topDepth : 0);
  }

  late final Set<int> _aboveKaab = {
    if (kaab != null) ...ancestorsOf(kaab!.id).skip(1).map((p) => p.id),
  };

  bool isAboveKaab(int id) => _aboveKaab.contains(id);

  /// The deepest generation; the names above كعب are not counted.
  late final int maxDepth = persons.where((p) => !_aboveKaab.contains(p.id)).fold(0, (m, p) {
    final d = generationDepth(p.id);
    return d > m ? d : m;
  });

  /// A father's children: sons first, then daughters (each in birth/entry order),
  /// so females are never mixed in with males anywhere in the app.
  List<Person> childrenOf(int id) => [...?_byFather[id]];

  /// [childrenOf] and the children recorded under their mother, found once for
  /// the whole tree: the screens ask for every name they draw.
  late final Map<int, List<Person>> _byFather = _grouped(persons, (p) => p.fatherId, (l) => _sonsFirst(l..sort(_byBirth)));
  late final Map<int, List<Person>> _byMother = _grouped(persons, (p) => p.motherId, (l) => l..sort(_byBirth));
  late final Map<int, List<Marriage>> _byHusband = _grouped(marriages, (m) => m.husbandId, (l) => l..sort(_byOrder));
  late final Map<int, List<Marriage>> _byWife = _grouped(marriages, (m) => m.wifeId, (l) => l..sort(_byOrder));

  static Map<int, List<T>> _grouped<T>(List<T> rows, int? Function(T) key, List<T> Function(List<T>) sorted) {
    final groups = <int, List<T>>{};
    for (final r in rows) {
      final k = key(r);
      if (k != null) (groups[k] ??= []).add(r);
    }
    return groups.map((k, l) => MapEntry(k, sorted(l)));
  }

  static int _byOrder(Marriage a, Marriage b) => a.order.compareTo(b.order);

  static List<Person> _sonsFirst(List<Person> l) => [
    ...l.where((p) => p.gender != Gender.female),
    ...l.where((p) => p.gender == Gender.female),
  ];

  /// By birth year; ties (and unknown years) keep the order they were entered.
  static int _byBirth(Person a, Person b) {
    final c = (a.birthYear ?? 1 << 30).compareTo(b.birthYear ?? 1 << 30);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  List<BatnGroup> childrenByBatn(int id) {
    final groups = <int, List<Person>>{};
    for (final k in childrenOf(id)) {
      groups.putIfAbsent(k.marriageId ?? 0, () => []).add(k);
    }
    final result = groups.entries.map((e) {
      final m = _marriageById[e.key];
      return BatnGroup(
        marriage: m,
        title: m?.title ?? 'ذرية غير مصنفة ببطن',
        children: e.value,
      );
    }).toList();
    result.sort(
      (a, b) => (a.marriage?.order ?? 999).compareTo(b.marriage?.order ?? 999),
    );
    return result;
  }

  /// Marriages of [husbandId], ordered.
  List<Marriage> marriagesOf(int husbandId) => [...?_byHusband[husbandId]];

  /// The mother as a person: her own record when the child is linked to it, or
  /// the wife of the marriage he was born of when that marriage names her record.
  Person? motherOf(Person p) =>
      byId(p.motherId) ?? byId(marriageById(p.marriageId)?.wifeId);

  /// The shortest way up from [p] to the Prophet ﷺ through fathers and mothers:
  /// each step is (person reached, true when reached through the mother).
  /// Null when [p] is not one of his descendants (or he is not in the tree).
  List<(Person, bool)>? pathToProphet(Person p, {int maxSteps = 80}) {
    if (isProphet(p)) return null;
    var frontier = <(Person, List<(Person, bool)>)>[(p, const [])];
    final seen = <int>{p.id};
    for (var depth = 0; depth < maxSteps && frontier.isNotEmpty; depth++) {
      final next = <(Person, List<(Person, bool)>)>[];
      for (final (cur, path) in frontier) {
        for (final (parent, viaMother) in [
          (byId(cur.fatherId), false),
          (motherOf(cur), true),
        ]) {
          if (parent == null || !seen.add(parent.id)) continue;
          final step = [...path, (parent, viaMother)];
          if (isProphet(parent)) return step;
          next.add((parent, step));
        }
      }
      frontier = next;
    }
    return null;
  }

  /// Everyone one step below [p]: his own children, and for a woman the
  /// children of the marriages she is the wife of (the Prophet's daughters).
  List<Person> kidsOf(Person p) {
    final seen = <int>{};
    return _sonsFirst([
      ...childrenOf(p.id),
      for (final m in marriagesOfWife(p.id)) ...childrenOfMarriage(m),
      ...?_byMother[p.id],
    ].where((c) => seen.add(c.id)).toList());
  }

  /// Marriages in which the wife is herself the person [personId] (for example
  /// a daughter of the Prophet), ordered by husband then marriage order.
  List<Marriage> marriagesOfWife(int personId) => [...?_byWife[personId]];

  /// The children of one marriage (one batn), in birth/entry order.
  List<Person> childrenOfMarriage(Marriage m) =>
      childrenOf(m.husbandId).where((c) => c.marriageId == m.id).toList();

  /// How many names stand under [id] at every depth: all of them go with him
  /// when he is moved or deleted.
  int descendantCount(int id) => _under[id] ?? 0;

  /// How many of them are alive.
  int livingUnder(int id) => _livingUnder[id] ?? 0;

  late final Map<int, int> _livingUnder = () {
    final n = <int, int>{};
    for (final p in persons) {
      if (!p.isAlive) continue;
      for (final a in ancestorsOf(p.id).skip(1)) {
        n[a.id] = (n[a.id] ?? 0) + 1;
      }
    }
    return n;
  }();

  /// The children whose line passes through [id], as [ancestorsOf] and
  /// [descendantCount] follow it: a woman's only when recorded under her alone.
  List<Person> lineChildrenOf(int id) => [
    ...childrenOf(id),
    ...?_byMother[id]?.where((c) => c.fatherId == null),
  ];

  late final Map<int, int> _under = () {
    final n = <int, int>{};
    for (final p in persons) {
      for (final a in ancestorsOf(p.id).skip(1)) {
        n[a.id] = (n[a.id] ?? 0) + 1;
      }
    }
    return n;
  }();

  /// حسين بن محمد برعاص, whose offspring [endedLines] is about; a test pins the
  /// id to the name (another حسين, 142, is among his descendants).
  static const husaynId = 119;

  /// The deceased of حسين's offspring, men and women, with no child recorded:
  /// the tree page draws them in bright red (owner, 2026-12-26: «انقطع نسله»).
  /// Worked out from the tree and never stored, so a child added later, or
  /// «حيّ», takes the colour off by itself.
  late final Set<int> endedLines = {
    for (final p in persons)
      if (!p.isAlive && !_mayHaveHiddenChildren(p) && kidsOf(p).isEmpty && _ofHusayn(p)) p.id,
  };

  /// By his fathers alone: one recorded under his mother is of another family
  /// («عائلة بوظاوي», 241), and nothing is known here of its line.
  bool _ofHusayn(Person p) =>
      lineIdsOf(p.id).contains(husaynId) && ancestorsOf(p.id).every((a) => a.fatherId != null || a.motherId == null);

  bool hasEnded(Person p) => endedLines.contains(p.id);

  /// An account that sees part of the tree misses the children of a daughter
  /// married outside it: where the server names her, or says nothing about it,
  /// she is not called childless.
  bool _mayHaveHiddenChildren(Person p) =>
      scope != null && p.gender == Gender.female && (scope!.mothersElsewhere?.contains(p.id) ?? true);

  bool isUnder(int id, int ancestorId) =>
      ancestorsOf(id).any((p) => p.id == ancestorId);

  KinshipEngine? _engine;

  /// Every way [a] and [b] are related, through fathers and recorded mothers
  /// (see [KinshipEngine]); empty when they share no ancestor in the tree.
  KinshipReport kinshipReport(int a, int b) {
    final pa = byId(a);
    final pb = byId(b);
    if (pa == null || pb == null) {
      return KinshipReport(
        pa ?? pb ?? const Person(id: 0, firstName: ''),
        pb ?? pa ?? const Person(id: 0, firstName: ''),
        const [],
      );
    }
    return (_engine ??= KinshipEngine(this)).report(pa, pb);
  }

  /// The closest relationship of blood between [a] and [b], or null when they
  /// share no ancestor in the tree.
  KinshipResult? kinship(int a, int b) {
    final r = kinshipReport(a, b).closestByBlood;
    if (r == null) return null;
    return KinshipResult(
      common: r.common,
      stepsA: r.stepsA,
      stepsB: r.stepsB,
      relationAr: r.term,
      pathA: r.pathA,
      pathB: r.pathB,
    );
  }

  /// The one Muhammad who is the son of Abdullah son of Abdulmuttalib — and
  /// only him, never another man who happens to be called Muhammad.
  bool isProphet(Person p) {
    if (p.firstName != 'محمد') return false;
    final father = byId(p.fatherId);
    if (father == null || father.firstName != 'عبدالله') return false;
    final grandfather = byId(father.fatherId);
    return grandfather != null && grandfather.firstName == 'عبدالمطلب';
  }

  /// Display name; the Prophet's name always carries «ﷺ».
  String nameOf(Person p, {bool asFather = false}) {
    final base = asFather ? p.asFather : p.firstName;
    return isProphet(p) ? '$base $kSalla' : base;
  }

  /// «فلان فلان فلان» (or «بنت» after a woman), optionally cut to the
  /// first [limit] links. The Prophet is recognised from the full chain.
  String nasabOf(int id, {int? limit}) {
    var chain = ancestorsOf(id);
    if (limit != null && chain.length > limit) chain = chain.sublist(0, limit);
    final b = StringBuffer();
    for (var i = 0; i < chain.length; i++) {
      if (i == 0) {
        b.write(nameOf(chain[0]));
      } else {
        b.write(
          '${chain[i - 1].fatherLink}${nameOf(chain[i], asFather: true)}',
        );
      }
    }
    return b.toString();
  }

  /// [nasabOf] for showing beside a name: at most [limit] names, and none above
  /// كعب (owner, 2026-12-19). A line that does not pass through him is as recorded.
  String shownNasabOf(int id, {required int limit}) =>
      nasabOf(id, limit: math.min(limit, ancestorsUpToKaab(id).length));

  /// The line of [person] from كعب (or the first ancestor of a line that does
  /// not pass through him) down to him, the way the
  /// tree chain draws it: through the Prophet ﷺ (and his daughter and the mothers)
  /// when the person descends from him, otherwise through the fathers alone.
  List<Person> lineFromRoot(Person person) {
    final prophet = this.prophet;
    final path = (prophet == null || isProphet(person))
        ? null
        : pathToProphet(person);
    final ends = (path != null || (prophet != null && isProphet(person)))
        ? prophet!
        : person;
    final chain = ancestorsUpToKaab(ends.id).reversed.toList();
    if (path != null) {
      final up = [(person, false), ...path]; // person -> ... -> the Prophet
      for (var i = up.length - 2; i >= 0; i--) {
        chain.add(up[i].$1);
      }
    }
    return chain;
  }

  /// «1- كعب» ... one name per line, down to [person]: for copying
  /// and sending. Honorifics written after a name («رضي الله عنه») are left out.
  String numberedNasab(Person person) {
    final b = StringBuffer();
    final chain = lineFromRoot(person);
    for (var i = 0; i < chain.length; i++) {
      final p = chain[i];
      final nick = (p.nickname ?? '')
          .replaceAll(RegExp(r'\s*رضي الله عنه\S*'), '')
          .trim();
      if (i > 0) b.writeln();
      b.write('${i + 1}- ${nameOf(p)}${nick.isEmpty ? '' : ' $nick'}');
    }
    return b.toString();
  }

  /// Matches name, nickname, place and lineage (first six links),
  /// ignoring Arabic spelling variants (أ/إ/آ, ة/ه, ى/ي, tashkeel). The names
  /// above كعب are not found (owner, 2026-12-19).
  List<Person> search(String query) {
    final q = normalizeArabic(query);
    if (q.isEmpty) return const [];
    bool hit(String? v) => v != null && normalizeArabic(v).contains(q);
    return persons
        .where(
          (p) =>
              !isAboveKaab(p.id) &&
              (hit(p.firstName) ||
                  hit(p.nickname) ||
                  hit(p.currentPlace) ||
                  hit(shownNasabOf(p.id, limit: 6))),
        )
        .toList();
  }

  Map<String, int> locations() {
    final map = <String, int>{};
    for (final p in persons) {
      final loc = p.currentPlace ?? 'غير محدد';
      map[loc] = (map[loc] ?? 0) + 1;
    }
    final sorted = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted);
  }
}
