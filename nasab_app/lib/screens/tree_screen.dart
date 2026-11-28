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

/// Descendants tree from the roots, rendered as a flat list so very deep
/// lineages (the real tree is ~80 generations) neither overflow the row
/// width nor nest thousands of widgets. The path to the selected person
/// starts expanded.
class _FullTreeView extends StatefulWidget {
  const _FullTreeView({required this.genealogy, required this.selectedId});
  final Genealogy genealogy;
  final int selectedId;

  @override
  State<_FullTreeView> createState() => _FullTreeViewState();
}

class _FullTreeViewState extends State<_FullTreeView> {
  static const _maxIndent = 6;
  late Set<int> _expanded = _initialExpanded();

  Set<int> _initialExpanded() => {
        for (final p in widget.genealogy.ancestorsOf(widget.selectedId).skip(1)) p.id,
        for (final r in _roots()) r.id,
      };

  @override
  void didUpdateWidget(covariant _FullTreeView old) {
    super.didUpdateWidget(old);
    if (old.selectedId != widget.selectedId) {
      _expanded = {..._expanded, ..._initialExpanded()};
    }
  }

  List<Person> _roots() => widget.genealogy.persons.where((p) => widget.genealogy.byId(p.fatherId) == null).toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  /// Visible rows in depth-first order (iterative: no recursion limit).
  List<(Person, int)> _rows() {
    final g = widget.genealogy;
    final out = <(Person, int)>[];
    final seen = <int>{};
    final stack = <(Person, int)>[for (final r in _roots().reversed) (r, 0)];
    while (stack.isNotEmpty) {
      final (p, depth) = stack.removeLast();
      if (!seen.add(p.id)) continue;
      out.add((p, depth));
      if (_expanded.contains(p.id)) {
        for (final c in g.childrenOf(p.id).reversed) {
          stack.add((c, depth + 1));
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return SectionCard(
      title: 'الشجرة الكاملة للفروع',
      icon: Icons.park_rounded,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(children: [for (final (p, depth) in rows) _row(context, p, depth)]),
    );
  }

  Widget _row(BuildContext context, Person p, int depth) {
    final kids = widget.genealogy.childrenOf(p.id).length;
    final open = _expanded.contains(p.id);
    final isSelected = p.id == widget.selectedId;
    final indent = (depth < _maxIndent ? depth : _maxIndent) * 14.0;
    return InkWell(
      onTap: () {
        context.read<FamilyStore>().select(p.id);
        openPerson(context, p.id);
      },
      child: Container(
        margin: EdgeInsetsDirectional.only(start: indent),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: depth == 0
            ? null
            : const BoxDecoration(border: BorderDirectional(start: BorderSide(color: AppColors.gold500, width: 1.5))),
        child: Row(
          children: [
            PersonAvatar(p, size: 32, highlighted: isSelected),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                p.firstName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: isSelected ? AppColors.emerald800 : AppColors.ink900,
                ),
              ),
            ),
            // Deep rows stop indenting; the generation number keeps the place.
            if (depth >= _maxIndent) ...[
              PillBadge('ج $depth', tone: BadgeTone.gold),
              const SizedBox(width: 4),
            ],
            if (kids > 0) ...[
              PillBadge('$kids', tone: BadgeTone.neutral),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: open ? 'طي' : 'توسيع',
                icon: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                onPressed: () => setState(() => open ? _expanded.remove(p.id) : _expanded.add(p.id)),
              ),
            ] else
              const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }
}
