import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/models/tree_scope.dart';

/// The tree as the server sends it to an account that sees its own line up to
/// [ceiling] and its own descendants: the twin of backend TreeScope and
/// ScopeSet::row, for tests of what such an account's app does with it.
({List<Person> persons, List<Marriage> marriages, TreeScopeInfo scope}) cutTree(
  List<Person> all,
  List<Marriage> marriages, {
  required int self,
  required int ceiling,
}) {
  final byId = {for (final p in all) p.id: p};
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

  final own = <int>{self};
  for (var grew = true; grew;) {
    grew = false;
    for (final p in all) {
      final up = p.fatherId ?? p.motherId;
      if (up != null && own.contains(up) && own.add(p.id)) grew = true;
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
  final persons = {...own, ...lineSet};

  final seenMarriages = {
    for (final m in marriages)
      if (own.contains(m.husbandId)) m.id,
    for (final id in lineSet)
      if (byId[id]!.marriageId case final int m when lineSet.contains(byMarriage[m]?.husbandId)) m,
  };

  final top = line.last;
  final aboveAll = chainOf(top).skip(1).toList();
  int? kaab;
  for (final (i, id) in [top, ...aboveAll].indexed) {
    final p = byId[id]!;
    if (p.firstName == 'كعب' && byId[p.fatherId]?.firstName == 'لؤي') {
      kaab = i;
      break;
    }
  }

  int? keep(int? id) => persons.contains(id) ? id : null;
  return (
    persons: [
      for (final p in all)
        if (persons.contains(p.id))
          Person.fromApi({
            ...p.toApiLite(),
            'father_id': keep(p.fatherId),
            'mother_id': keep(p.motherId),
            'marriage_id': seenMarriages.contains(p.marriageId) ? p.marriageId : null,
          }),
    ],
    marriages: [for (final m in marriages) if (seenMarriages.contains(m.id)) m],
    scope: TreeScopeInfo(
      hash: 'cut-$self-$ceiling',
      topId: top,
      topDepth: kaab ?? aboveAll.length,
      throughKaab: kaab != null,
      above: kaab == null ? aboveAll : aboveAll.sublist(0, kaab),
    ),
  );
}
