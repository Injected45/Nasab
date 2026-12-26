import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/person_picker.dart' show personLineage;
import 'person_detail_screen.dart';

const _hint = 'ابحث بالاسم أو اللقب أو المدينة...';

/// The search of the tree tab (owner, 2026-12-23): the shorter app has no home
/// page, and so had no search. The home page's search, on a page of its own:
/// typing in the tree's page would draw its long chain again on every letter
/// and move it from where the user left it.
class TreeSearchScreen extends StatefulWidget {
  const TreeSearchScreen({super.key});

  @override
  State<TreeSearchScreen> createState() => _TreeSearchScreenState();
}

class _TreeSearchScreenState extends State<TreeSearchScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final searching = _search.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('البحث في الشجرة')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: TextField(
                selectionWidthStyle: kTightSelection,
                contextMenuBuilder: editMenu,
                selectAllOnFocus: false,
                key: const Key('tree-search-field'),
                autofocus: true,
                inputFormatters: kWesternDigits,
                controller: _search,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: _hint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
          ),
          // Back from the card comes to the same results, for another of the
          // same name.
          if (searching) PersonSearchResults(results: g.search(_search.text)),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }
}

/// The names found, as rows made only as they are reached: one letter matches
/// nearly everyone, and every key pressed would stop the app for a moment.
/// A tap selects the name and opens his card; [onPicked] follows it.
class PersonSearchResults extends StatelessWidget {
  const PersonSearchResults({super.key, required this.results, this.onPicked});
  final List<Person> results;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final store = context.read<FamilyStore>();
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      sliver: results.isEmpty
          ? const SliverToBoxAdapter(
              child: SectionCard(
                title: 'نتائج البحث',
                icon: Icons.manage_search_rounded,
                trailing: PillBadge('0'),
                child: EmptyHint('لا توجد نتائج مطابقة.'),
              ),
            )
          : SliverSectionCard(
              title: 'نتائج البحث',
              icon: Icons.manage_search_rounded,
              trailing: PillBadge('${results.length}'),
              itemCount: results.length,
              itemBuilder: (context, i) {
                final p = results[i];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PersonAvatar(p, size: 40),
                  title: Text(
                    store.genealogy.nameOf(p),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  // the line of fathers tells two people of the same name apart
                  subtitle: Text(
                    [personLineage(store.genealogy, p), p.currentPlace].whereType<String>().join('\n'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('#${p.id}', style: const TextStyle(color: AppColors.ink500)),
                      const Icon(Icons.chevron_left_rounded),
                    ],
                  ),
                  onTap: () {
                    store.select(p.id);
                    openPerson(context, p.id);
                    onPicked?.call();
                  },
                );
              },
            ),
    );
  }
}
