import '../models/marriage.dart';
import '../models/person.dart';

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
  Genealogy(List<Person> persons, List<Marriage> marriages)
    : persons = List.unmodifiable(persons),
      marriages = List.unmodifiable(marriages),
      _byId = {for (final p in persons) p.id: p},
      _marriageById = {for (final m in marriages) m.id: m};

  final List<Person> persons;
  final List<Marriage> marriages;
  final Map<int, Person> _byId;
  final Map<int, Marriage> _marriageById;

  Person? byId(int? id) => id == null ? null : _byId[id];
  Marriage? marriageById(int? id) => id == null ? null : _marriageById[id];

  List<Person> ancestorsOf(int id) {
    final chain = <Person>[];
    final seen = <int>{};
    var curr = _byId[id];
    while (curr != null && seen.add(curr.id)) {
      chain.add(curr);
      curr = byId(curr.fatherId);
    }
    return chain;
  }

  int generationDepth(int id) {
    final n = ancestorsOf(id).length;
    return n == 0 ? 0 : n - 1;
  }

  int get maxDepth => persons.fold(0, (m, p) {
    final d = generationDepth(p.id);
    return d > m ? d : m;
  });

  List<Person> childrenOf(int id) =>
      persons.where((p) => p.fatherId == id).toList()..sort(_byBirth);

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
  List<Marriage> marriagesOf(int husbandId) =>
      marriages.where((m) => m.husbandId == husbandId).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// The mother as a person, when her marriage links to her own record.
  Person? motherOf(Person p) => byId(marriageById(p.marriageId)?.wifeId);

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
    return [
      ...childrenOf(p.id),
      for (final m in marriagesOfWife(p.id)) ...childrenOfMarriage(m),
    ].where((c) => seen.add(c.id)).toList();
  }

  /// Marriages in which the wife is herself the person [personId] (for example
  /// a daughter of the Prophet), ordered by husband then marriage order.
  List<Marriage> marriagesOfWife(int personId) =>
      marriages.where((m) => m.wifeId == personId).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// The children of one marriage (one batn), in birth/entry order.
  List<Person> childrenOfMarriage(Marriage m) =>
      childrenOf(m.husbandId).where((c) => c.marriageId == m.id).toList();

  bool isUnder(int id, int ancestorId) =>
      ancestorsOf(id).any((p) => p.id == ancestorId);

  KinshipResult? kinship(int a, int b) {
    final aList = ancestorsOf(a);
    final bList = ancestorsOf(b);
    final bIndex = {for (var i = 0; i < bList.length; i++) bList[i].id: i};
    for (var i = 0; i < aList.length; i++) {
      final j = bIndex[aList[i].id];
      if (j != null) {
        return KinshipResult(
          common: aList[i],
          stepsA: i,
          stepsB: j,
          relationAr: _relation(i, j, female: byId(a)?.gender == Gender.female),
          pathA: aList.sublist(0, i + 1),
          pathB: bList.sublist(0, j + 1),
        );
      }
    }
    return null;
  }

  /// Relation of A to B given each one's distance to the common ancestor.
  /// Feminine wording when A is a woman (عمة، بنت أخ، حفيدة ...).
  static String _relation(int a, int b, {bool female = false}) {
    final son = female ? 'بنت' : 'ابن';
    if (a == 0 && b == 0) return 'نفس الشخص';
    if (a == 0) {
      return switch (b) {
        1 => 'أب',
        2 => 'جد',
        _ => 'جد أعلى (بفارق $b أجيال)',
      };
    }
    if (b == 0) {
      return switch (a) {
        1 => son,
        2 => female ? 'حفيدة' : 'حفيد',
        _ => 'من الذرية (بفارق $a أجيال)',
      };
    }
    if (a == 1 && b == 1) return female ? 'أخت' : 'أخ';
    if (a == 1 && b == 2) return female ? 'عمة' : 'عم';
    if (a == 2 && b == 1) return '$son أخ';
    if (a == 2 && b == 2) return '$son عم';
    if (a == 1 && b == 3) return female ? 'عمة الأب' : 'عم الأب';
    if (a == 3 && b == 1) return female ? 'حفيدة الأخ' : 'حفيد الأخ';
    return 'قريب من الدرجة ${a + b}';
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

  /// «فلان بن فلان بن فلان» (or «بنت» after a woman), optionally cut to the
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
          ' ${chain[i - 1].sonOrDaughter} ${nameOf(chain[i], asFather: true)}',
        );
      }
    }
    return b.toString();
  }

  /// The whole line of [person] from the first ancestor down to him, the way the
  /// tree chain draws it: through the Prophet ﷺ (and his daughter and the mothers)
  /// when the person descends from him, otherwise through the fathers alone.
  List<Person> lineFromRoot(Person person) {
    final prophet = persons.where(isProphet).firstOrNull;
    final path = (prophet == null || isProphet(person))
        ? null
        : pathToProphet(person);
    final ends = (path != null || (prophet != null && isProphet(person)))
        ? prophet!
        : person;
    final chain = ancestorsOf(ends.id).reversed.toList();
    if (path != null) {
      final up = [(person, false), ...path]; // person -> ... -> the Prophet
      for (var i = up.length - 2; i >= 0; i--) {
        chain.add(up[i].$1);
      }
    }
    return chain;
  }

  /// «1- آدم عليه السلام» ... one name per line, down to [person]: for copying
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

  List<Person> search(String query) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return persons
        .where(
          (p) =>
              p.firstName.contains(q) ||
              (p.nickname?.contains(q) ?? false) ||
              (p.currentPlace?.contains(q) ?? false),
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
