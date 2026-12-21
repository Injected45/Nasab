import '../models/marriage.dart';
import '../models/person.dart';

/// The part of the tree an account sees, by the same rules as backend
/// TreeScope (owner, 2026-12-21 and 2026-12-22): his line from [self] up to
/// [ceiling], the line the app draws through his mother to the Prophet ﷺ when
/// the ceiling is on it, and the whole offspring of [branch], one of that line
/// (null or one not on it: his own). Of an ancestor above that branch, only
/// the marriage the line passes through.
///
/// The users form counts what a subscriber will see with it; the tests cut the
/// tree with it as the server would (test/fixtures/scoped_tree.dart).
({Set<int> persons, Set<int> marriages, List<int> line}) seenPart(
  List<Person> all,
  List<Marriage> marriages, {
  required int self,
  required int ceiling,
  int? branch,
}) {
  final byId = {for (final p in all) p.id: p};
  if (!byId.containsKey(self)) return (persons: <int>{}, marriages: <int>{}, line: const <int>[]);
  int? parent(int id) => byId[id]?.fatherId ?? byId[id]?.motherId;
  List<int> chainOf(int id) {
    final chain = <int>[];
    for (int? at = id; at != null && byId.containsKey(at) && !chain.contains(at); at = parent(at)) {
      chain.add(at);
    }
    return chain;
  }

  final full = chainOf(self);
  final at = full.indexOf(ceiling);
  final line = at < 0 ? [self] : full.sublist(0, at + 1);
  final root = line.contains(branch) ? branch! : self;

  final children = <int, List<int>>{};
  for (final p in all) {
    if ((p.fatherId ?? p.motherId) case final int up) (children[up] ??= []).add(p.id);
  }
  final own = <int>{root};
  for (final queue = [root]; queue.isNotEmpty;) {
    for (final c in children[queue.removeLast()] ?? const <int>[]) {
      if (own.add(c)) queue.add(c);
    }
  }

  // The line as the app draws it: through his mother to the Prophet ﷺ, then
  // the Prophet's fathers. It joins when the ceiling is on it.
  final byMarriage = {for (final m in marriages) m.id: m};
  bool isProphet(int id) {
    final p = byId[id], f = byId[p?.fatherId];
    return p?.firstName == 'محمد' && f?.firstName == 'عبدالله' && byId[f?.fatherId]?.firstName == 'عبدالمطلب';
  }

  List<int> throughProphet() {
    if (isProphet(self)) return const [];
    final from = <int, int?>{self: null};
    var frontier = [self];
    for (var depth = 0; depth < 80 && frontier.isNotEmpty; depth++) {
      final next = <int>[];
      for (final at in frontier) {
        final p = byId[at]!;
        for (final up in [p.fatherId, p.motherId ?? byMarriage[p.marriageId]?.wifeId]) {
          if (up == null || !byId.containsKey(up) || from.containsKey(up)) continue;
          from[up] = at;
          if (isProphet(up)) {
            final path = <int>[];
            for (int? x = at; x != null; x = from[x]) {
              path.insert(0, x);
            }
            return [...path, ...chainOf(up)];
          }
          next.add(up);
        }
      }
      frontier = next;
    }
    return const [];
  }

  final drawn = throughProphet();
  final reach = drawn.indexOf(ceiling);
  final lineSet = {...line, if (reach >= 0 && line.length > 1) ...drawn.sublist(0, reach + 1)};

  return (
    persons: {...own, ...lineSet},
    marriages: {
      for (final m in marriages)
        if (own.contains(m.husbandId)) m.id,
      for (final id in lineSet)
        if (byId[id]!.marriageId case final int m when lineSet.contains(byMarriage[m]?.husbandId)) m,
    },
    line: line,
  );
}
