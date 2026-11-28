import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../state/ui_memory.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/page_header.dart';
import 'person_detail_screen.dart';
import 'person_chart.dart';

enum TreeView { chart, trunk, lineage, batn, full }

/// Lets the shell ask the tree tab to step back inside itself first.
class TreeBackController {
  bool Function()? _handler;

  /// True when the tree consumed the back press (it left a sub-view).
  bool handle() => _handler?.call() ?? false;
}

class TreeScreen extends StatefulWidget {
  const TreeScreen({super.key, this.onBack, this.controller});
  final TreeBackController? controller;

  /// Leaves the tab (back to the home screen).
  final VoidCallback? onBack;

  @override
  State<TreeScreen> createState() => _TreeScreenState();
}

class _TreeScreenState extends State<TreeScreen> {
  late TreeView _view;
  final _scroll = ScrollController();

  bool _userScrolled = false;
  bool _restoring = false; // our own jumps must not overwrite the saved spot

  /// The opened names settle over the first frames, so keep trying until the
  /// page is long enough to reach the saved spot (or the user starts scrolling).
  void _restoreScroll(double target, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolled) {
        _restoring = false;
        return;
      }
      if (_scroll.hasClients) {
        final max = _scroll.position.maxScrollExtent;
        _scroll.jumpTo(target.clamp(0.0, max));
        if (max >= target - 1) {
          _restoring = false;
          return;
        }
      }
      if (tries > 0) {
        _restoreScroll(target, tries - 1);
      } else {
        _restoring = false;
      }
    });
  }

  void _setView(TreeView v) {
    setState(() => _view = v);
    UiMemory.setValue('treeView', v.index);
    UiMemory.setValue('treeScroll', 0.0);
  }

  /// Back inside the tree: any sub-view returns to the default (trunk) view.
  bool _stepBack() {
    if (_view == TreeView.trunk) return false;
    _setView(TreeView.trunk);
    return true;
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._handler = _stepBack;
    final saved = UiMemory.getInt('treeView');
    _view = (saved != null && saved >= 0 && saved < TreeView.values.length)
        ? TreeView.values[saved]
        : TreeView.trunk;
    // Back to where the user stopped, once the opened names have been laid out.
    final offset = UiMemory.getDouble('treeScroll');
    if (offset != null && offset > 0) {
      _restoring = true;
      _restoreScroll(offset, 40);
    }
  }

  @override
  void dispose() {
    widget.controller?._handler = null;
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final selected = store.selected!;

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth != 0) return false;
        if (n is ScrollStartNotification && n.dragDetails != null) {
          _userScrolled = true;
        }
        if (n is ScrollEndNotification && !_restoring) {
          UiMemory.setValue('treeScroll', n.metrics.pixels);
        }
        return false;
      },
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 100),
        children: [
          PageHeader(
            title: 'شجرة النسب',
            onBack: () {
              if (!_stepBack()) widget.onBack?.call();
            },
            subtitle: 'المحدد: ${g.nameOf(selected)}',
            bottom: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (v, label) in const [
                  (TreeView.trunk, 'السلسلة'),
                  (TreeView.chart, 'المخطط'),
                  (TreeView.lineage, 'النسب'),
                  (TreeView.batn, 'البطون'),
                  (TreeView.full, 'الفروع'),
                ])
                  _TabChip(
                    label: label,
                    selected: _view == v,
                    onTap: () => _setView(v),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: switch (_view) {
              TreeView.chart => PersonChartView(person: selected),
              TreeView.trunk => FullChainView(person: selected),
              TreeView.lineage => _LineageView(
                chain: g.ancestorsOf(selected.id),
              ),
              TreeView.batn => _BatnView(
                person: selected,
                groups: g.childrenByBatn(selected.id),
              ),
              TreeView.full => _FullTreeView(
                genealogy: g,
                selectedId: selected.id,
              ),
            },
          ),
        ],
      ),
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
    final g = store.genealogy;
    return SectionCard(
      title: 'عمود النسب من الجذر الأعلى إلى المحدد',
      icon: Icons.timeline_rounded,
      trailing: PillBadge('${chain.length} حلقات', tone: BadgeTone.green),
      child: Column(
        children: [
          for (var i = chain.length - 1; i >= 0; i--)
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
                          color: i == chain.length - 1
                              ? Colors.transparent
                              : AppColors.gold500,
                        ),
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == 0 ? AppColors.emerald800 : Colors.white,
                            border: Border.all(
                              color: i == 0
                                  ? AppColors.emerald800
                                  : AppColors.gold500,
                              width: 3,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            width: 2,
                            color: i == 0
                                ? Colors.transparent
                                : AppColors.gold500,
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              g.nameOf(chain[i]),
                                              style: AppTheme.naskh(size: 18),
                                            ),
                                          ),
                                          if (chain[i].isLocked) ...[
                                            const SizedBox(width: 6),
                                            const Icon(
                                              Icons.lock_rounded,
                                              size: 14,
                                              color: AppColors.gold600,
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (chain[i].nickname != null)
                                        Text(
                                          chain[i].nickname!,
                                          style: AppTheme.naskh(
                                            size: 14.5,
                                            weight: FontWeight.w400,
                                            color: AppColors.ink500,
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          VerificationBadge(
                                            chain[i].verification,
                                          ),
                                          if (chain[i].currentPlace != null)
                                            PillBadge(
                                              chain[i].currentPlace!,
                                              tone: BadgeTone.neutral,
                                              icon: Icons.place_outlined,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                PillBadge(
                                  i == 0
                                      ? 'المحدد'
                                      : (chain[i].gender == Gender.female
                                            ? 'الجدة $i'
                                            : 'الجد $i'),
                                  tone: i == 0
                                      ? BadgeTone.green
                                      : BadgeTone.gold,
                                ),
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
    final genealogy = context.read<FamilyStore>().genealogy;
    return SectionCard(
      title: 'ذرية ${genealogy.nameOf(person)} حسب البطون',
      icon: Icons.call_split_rounded,
      trailing: PillBadge('${groups.length} بطون', tone: BadgeTone.green),
      child: groups.isEmpty
          ? const EmptyHint(
              'لا توجد ذرية مسجلة مباشرة تحت هذا الاسم في البيانات الحالية.',
            )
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
    final g = store.genealogy;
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
              Expanded(
                child: Text(
                  group.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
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
                  label: Text(
                    '${g.nameOf(c)} (${c.birthYear == null ? 'سنة غير محددة' : Person.formatYear(c.birthYear)})',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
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
    final roots = genealogy.persons
        .where((p) => genealogy.byId(p.fatherId) == null)
        .toList();
    final path = genealogy.ancestorsOf(selectedId).map((p) => p.id).toSet();
    return SectionCard(
      title: 'الشجرة الكاملة للفروع',
      icon: Icons.park_rounded,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        children: [
          for (final r in roots)
            _TreeNode(
              person: r,
              genealogy: genealogy,
              path: path,
              selectedId: selectedId,
              depth: 0,
              visited: const {},
            ),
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
    final kids = visited.contains(person.id)
        ? const <Person>[]
        : genealogy.childrenOf(person.id);
    final isSelected = person.id == selectedId;
    final store = context.read<FamilyStore>();
    final title = Row(
      children: [
        PersonAvatar(person, size: 32, highlighted: isSelected),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            genealogy.nameOf(person),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isSelected ? AppColors.emerald800 : AppColors.ink900,
            ),
          ),
        ),
        if (kids.isNotEmpty)
          PillBadge('${kids.length}', tone: BadgeTone.neutral),
      ],
    );
    void onTap() {
      store.select(person.id);
      openPerson(context, person.id);
    }

    final inner = kids.isEmpty
        ? ListTile(
            dense: true,
            contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            title: title,
            onTap: onTap,
          )
        : ExpansionTile(
            key: PageStorageKey('node-${person.id}'),
            dense: true,
            tilePadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            initiallyExpanded:
                path.contains(person.id) && !isSelected || depth < 1,
            shape: const Border(),
            collapsedShape: const Border(),
            title: GestureDetector(onLongPress: onTap, child: title),
            subtitle: const Text(
              'اضغط مطولاً لفتح البطاقة',
              style: TextStyle(fontSize: 10.5, color: AppColors.ink500),
            ),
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
        border: BorderDirectional(
          start: BorderSide(color: AppColors.gold500, width: 1.5),
        ),
      ),
      child: inner,
    );
  }
}

/// A tab button for the dark header: gold when selected, soft glass otherwise.
class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(
      side: BorderSide(color: AppColors.gold400.withValues(alpha: 0.45)),
    );
    return Material(
      color: selected
          ? AppColors.gold500
          : Colors.white.withValues(alpha: 0.12),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppColors.emerald950 : Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
