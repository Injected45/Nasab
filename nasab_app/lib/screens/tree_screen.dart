import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/page_header.dart';
import 'person_detail_screen.dart';

enum TreeView { lineage, batn, full }

class TreeScreen extends StatefulWidget {
  const TreeScreen({super.key});

  @override
  State<TreeScreen> createState() => _TreeScreenState();
}

class _TreeScreenState extends State<TreeScreen> {
  TreeView _view = TreeView.lineage;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final selected = store.selected;

    return ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        PageHeader(
          title: 'شجرة النسب',
          subtitle: 'المحدد: ${selected.firstName}',
          bottom: SegmentedButton<TreeView>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              foregroundColor: Colors.white,
              selectedBackgroundColor: AppColors.gold500,
              selectedForegroundColor: AppColors.emerald950,
              side: BorderSide(color: AppColors.gold400.withValues(alpha: 0.4)),
            ),
            segments: const [
              ButtonSegment(value: TreeView.lineage, label: Text('عمود النسب'), icon: Icon(Icons.north_rounded, size: 18)),
              ButtonSegment(value: TreeView.batn, label: Text('البطون'), icon: Icon(Icons.call_split_rounded, size: 18)),
              ButtonSegment(value: TreeView.full, label: Text('الفروع'), icon: Icon(Icons.park_rounded, size: 18)),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: switch (_view) {
            TreeView.lineage => _LineageView(chain: g.ancestorsOf(selected.id)),
            TreeView.batn => _BatnView(person: selected, groups: g.childrenByBatn(selected.id)),
            TreeView.full => _FullTreeView(genealogy: g, selectedId: selected.id),
          },
        ),
      ],
    );
  }
}

/// Vertical timeline from the selected person up to the root.
class _LineageView extends StatelessWidget {
  const _LineageView({required this.chain});
  final List<Person> chain;

  @override
  Widget build(BuildContext context) {
    final store = context.read<FamilyStore>();
    return SectionCard(
      title: 'عمود النسب الصاعد (حتى الجذر الأعلى)',
      icon: Icons.timeline_rounded,
      trailing: PillBadge('${chain.length} حلقات', tone: BadgeTone.green),
      child: Column(
        children: [
          for (var i = 0; i < chain.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 28,
                    child: Column(
                      children: [
                        Container(
                          width: 2,
                          height: 18,
                          color: i == 0 ? Colors.transparent : AppColors.gold500,
                        ),
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == 0 ? AppColors.emerald800 : Colors.white,
                            border: Border.all(color: i == 0 ? AppColors.emerald800 : AppColors.gold500, width: 3),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            width: 2,
                            color: i == chain.length - 1 ? Colors.transparent : AppColors.gold500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Material(
                        color: i == 0 ? AppColors.emerald100 : AppColors.sand50,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            store.select(chain[i].id);
                            openPerson(context, chain[i].id);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(chain[i].firstName,
                                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                          ),
                                          if (chain[i].isLocked) ...[
                                            const SizedBox(width: 6),
                                            const Icon(Icons.lock_rounded, size: 14, color: AppColors.gold600),
                                          ],
                                        ],
                                      ),
                                      if (chain[i].nickname != null)
                                        Text(chain[i].nickname!, style: const TextStyle(color: AppColors.ink500, fontSize: 12)),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          VerificationBadge(chain[i].verification),
                                          if (chain[i].currentPlace != null)
                                            PillBadge(chain[i].currentPlace!, tone: BadgeTone.neutral, icon: Icons.place_outlined),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                PillBadge(i == 0 ? 'المحدد' : 'الجد $i', tone: i == 0 ? BadgeTone.green : BadgeTone.gold),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BatnView extends StatelessWidget {
  const _BatnView({required this.person, required this.groups});
  final Person person;
  final List<BatnGroup> groups;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'ذرية ${person.firstName} حسب البطون',
      icon: Icons.call_split_rounded,
      trailing: PillBadge('${groups.length} بطون', tone: BadgeTone.green),
      child: groups.isEmpty
          ? const EmptyHint('لا توجد ذرية مسجلة مباشرة تحت هذا الاسم في البيانات الحالية.')
          : Column(children: [for (final b in groups) BatnBox(group: b)]),
    );
  }
}

/// Dashed-gold box listing one batn's children. Shared with the detail screen.
class BatnBox extends StatelessWidget {
  const BatnBox({super.key, required this.group});
  final BatnGroup group;

  @override
  Widget build(BuildContext context) {
    final store = context.read<FamilyStore>();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(group.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5))),
              PillBadge('${group.children.length} أبناء'),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in group.children)
                ActionChip(
                  avatar: PersonAvatar(c, size: 24),
                  backgroundColor: AppColors.emerald100,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  label: Text('${c.firstName} (${c.birthYear == null ? 'سنة غير محددة' : Person.formatYear(c.birthYear)})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  onPressed: () {
                    store.select(c.id);
                    openPerson(context, c.id);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Collapsible descendants tree from the root; branches leading to the
/// selected person start expanded.
class _FullTreeView extends StatelessWidget {
  const _FullTreeView({required this.genealogy, required this.selectedId});
  final Genealogy genealogy;
  final int selectedId;

  @override
  Widget build(BuildContext context) {
    final roots = genealogy.persons.where((p) => genealogy.byId(p.fatherId) == null).toList();
    final path = genealogy.ancestorsOf(selectedId).map((p) => p.id).toSet();
    return SectionCard(
      title: 'الشجرة الكاملة للفروع',
      icon: Icons.park_rounded,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        children: [
          for (final r in roots)
            _TreeNode(person: r, genealogy: genealogy, path: path, selectedId: selectedId, depth: 0, visited: const {}),
        ],
      ),
    );
  }
}

class _TreeNode extends StatelessWidget {
  const _TreeNode({
    required this.person,
    required this.genealogy,
    required this.path,
    required this.selectedId,
    required this.depth,
    required this.visited,
  });

  final Person person;
  final Genealogy genealogy;
  final Set<int> path;
  final int selectedId;
  final int depth;
  final Set<int> visited;

  @override
  Widget build(BuildContext context) {
    final kids = visited.contains(person.id) ? const <Person>[] : genealogy.childrenOf(person.id);
    final isSelected = person.id == selectedId;
    final store = context.read<FamilyStore>();
    final title = Row(
      children: [
        PersonAvatar(person, size: 32, highlighted: isSelected),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            person.firstName,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isSelected ? AppColors.emerald800 : AppColors.ink900,
            ),
          ),
        ),
        if (kids.isNotEmpty) PillBadge('${kids.length}', tone: BadgeTone.neutral),
      ],
    );
    void onTap() {
      store.select(person.id);
      openPerson(context, person.id);
    }

    final inner = kids.isEmpty
        ? ListTile(dense: true, contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8), title: title, onTap: onTap)
        : ExpansionTile(
            key: PageStorageKey('node-${person.id}'),
            dense: true,
            tilePadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            initiallyExpanded: path.contains(person.id) && !isSelected || depth < 1,
            shape: const Border(),
            collapsedShape: const Border(),
            title: GestureDetector(onLongPress: onTap, child: title),
            subtitle: const Text('اضغط مطولاً لفتح البطاقة', style: TextStyle(fontSize: 10.5, color: AppColors.ink500)),
            childrenPadding: EdgeInsets.zero,
            children: [
              for (final k in kids)
                _TreeNode(
                  person: k,
                  genealogy: genealogy,
                  path: path,
                  selectedId: selectedId,
                  depth: depth + 1,
                  visited: {...visited, person.id},
                ),
            ],
          );
    if (depth == 0) return inner;
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 14),
      decoration: const BoxDecoration(
        border: BorderDirectional(start: BorderSide(color: AppColors.gold500, width: 1.5)),
      ),
      child: inner,
    );
  }
}
