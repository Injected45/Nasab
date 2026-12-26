import 'package:nasab_app/domain/tree_cut.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/models/tree_scope.dart';

/// The tree as the server sends it to an account that sees its own line up to
/// [ceiling] and the whole offspring of [branch] (null: his own): the twin of
/// backend TreeScope and ScopeSet::row, for tests of what such an account's app
/// does with it. Which names are in is [seenPart], the app's own twin.
({List<Person> persons, List<Marriage> marriages, TreeScopeInfo scope}) cutTree(
  List<Person> all,
  List<Marriage> marriages, {
  required int self,
  required int ceiling,
  int? branch,
}) {
  final byId = {for (final p in all) p.id: p};
  final seen = seenPart(all, marriages, self: self, ceiling: ceiling, branch: branch);
  final persons = seen.persons;

  final top = seen.line.last;
  final aboveAll = <int>[];
  for (int? at = byId[top]?.fatherId ?? byId[top]?.motherId;
      at != null && byId.containsKey(at) && !aboveAll.contains(at) && at != top;
      at = byId[at]!.fatherId ?? byId[at]!.motherId) {
    aboveAll.add(at);
  }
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
            'marriage_id': seen.marriages.contains(p.marriageId) ? p.marriageId : null,
          }),
    ],
    marriages: [for (final m in marriages) if (seen.marriages.contains(m.id)) m],
    scope: TreeScopeInfo(
      hash: 'cut-$self-$ceiling${branch == null ? '' : '-$branch'}',
      topId: top,
      topDepth: kaab ?? aboveAll.length,
      throughKaab: kaab != null,
      above: kaab == null ? aboveAll : aboveAll.sublist(0, kaab),
      mothersElsewhere: [
        for (final id in {
          for (final p in all)
            if (!persons.contains(p.id))
              for (final m in marriages)
                if (m.id == p.marriageId && persons.contains(m.wifeId)) m.wifeId!,
        }) id,
      ]..sort(),
    ),
  );
}
