import 'arabic_normalizer.dart';
import '../models/marriage.dart';
import '../models/person.dart';

class BatnGroup {
  const BatnGroup({required this.marriage, required this.title, required this.children});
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

  List<Person> childrenOf(int id) => persons.where((p) => p.fatherId == id).toList()
    ..sort(_byBirth);

  static int _byBirth(Person a, Person b) =>
      (a.birthYear ?? 1 << 30).compareTo(b.birthYear ?? 1 << 30);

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
    result.sort((a, b) => (a.marriage?.order ?? 999).compareTo(b.marriage?.order ?? 999));
    return result;
  }

  /// Marriages of [husbandId], ordered.
  List<Marriage> marriagesOf(int husbandId) =>
      marriages.where((m) => m.husbandId == husbandId).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  bool isUnder(int id, int ancestorId) => ancestorsOf(id).any((p) => p.id == ancestorId);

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
          relationAr: _relation(i, j),
          pathA: aList.sublist(0, i + 1),
          pathB: bList.sublist(0, j + 1),
        );
      }
    }
    return null;
  }

  /// Relation of A to B given each one's distance to the common ancestor.
  static String _relation(int a, int b) {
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
        1 => 'ابن',
        2 => 'حفيد',
        _ => 'من الذرية (بفارق $a أجيال)',
      };
    }
    if (a == 1 && b == 1) return 'أخ';
    if (a == 1 && b == 2) return 'عم';
    if (a == 2 && b == 1) return 'ابن أخ';
    if (a == 2 && b == 2) return 'ابن عم';
    if (a == 1 && b == 3) return 'عم الأب';
    if (a == 3 && b == 1) return 'حفيد الأخ';
    return 'قريب من الدرجة ${a + b}';
  }

  /// Matches name, nickname and place, ignoring Arabic spelling variants.
  List<Person> search(String query) {
    final q = normalizeArabic(query);
    if (q.isEmpty) return const [];
    bool hit(String? v) => v != null && normalizeArabic(v).contains(q);
    return persons.where((p) => hit(p.firstName) || hit(p.nickname) || hit(p.currentPlace)).toList();
  }

  Map<String, int> locations() {
    final map = <String, int>{};
    for (final p in persons) {
      final loc = p.currentPlace ?? 'غير محدد';
      map[loc] = (map[loc] ?? 0) + 1;
    }
    final sorted = map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted);
  }
}
