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
  /// The chain page opens at the Prophet ﷺ until the user picks another start.
  /// (Tests that start from برعاص change this.)
  @visibleForTesting
  static String defaultAnchor = 'prophet';

  const TreeScreen({super.key, this.onBack, this.controller});
  final TreeBackController? controller;

  /// Leaves the tab (back to the home screen).
  final VoidCallback? onBack;

  @override
  State<TreeScreen> createState() => _TreeScreenState();
}

class _TreeScreenState extends State<TreeScreen> {
  late TreeView _view;

  /// The fixed start buttons of the chain: kaab / prophet / baras.
  late String _anchor;
  final _scroll = ScrollController();

  /// The person the chart is centred on after a tap on a name inside it. null =
  /// the chart stands on محمد الملقب برعاص: every time the chart tab is opened.
  int? _chartCenter;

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

  void _pickAnchor(String a) {
    setState(() {
      _anchor = a;
      _view = TreeView.trunk;
    });
    UiMemory.setValue('treeAnchor', a);
    UiMemory.setValue('treeView', TreeView.trunk.index);
    UiMemory.setValue('treeScroll', 0.0);
    _userScrolled = true;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setView(TreeView v) {
    setState(() {
      _view = v;
      if (v == TreeView.chart) _chartCenter = null;
    });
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
    _anchor = UiMemory.getString('treeAnchor') ?? TreeScreen.defaultAnchor;
    if (_anchor == 'adam') {
      // Builds up to 39 had a button for آدم: a phone left on it opens at the start.
      _anchor = TreeScreen.defaultAnchor;
      UiMemory.setValue('treeAnchor', _anchor);
      UiMemory.setValue('treeScroll', 0.0);
    }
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

  /// The chart stands on محمد الملقب برعاص; a tap on a name inside it centres the
  /// chart on him, and the button brings it back to برعاص.
  Widget _chartBody(Genealogy g, Person? baras, Person selected) {
    final centre = g.byId(_chartCenter) ?? baras ?? selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (baras != null && centre.id != baras.id)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ActionChip(
                key: const Key('chart-back-baras'),
                avatar: const Icon(Icons.undo_rounded, size: 18),
                label: Text('العودة إلى محمد برعاص', style: AppTheme.naskh(size: 15)),
                onPressed: () => setState(() => _chartCenter = null),
              ),
            ),
          ),
        PersonChartView(
          person: centre,
          onCenter: (p) => setState(() => _chartCenter = p.id),
        ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final prophet = g.prophet;
    final baras = g.baras;
    final kaab = g.kaab;
    final anchors = <(String, String, Person)>[
      if (kaab != null) ('kaab', 'كعب', kaab),
      if (prophet != null) ('prophet', 'محمد ﷺ', prophet),
      if (baras != null) ('baras', 'محمد الملقب برعاص', baras),
    ];
    // The chain starts at the chosen fixed name, never at the selected person.
    final anchorPerson = anchors.isEmpty
        ? null
        : (anchors.where((a) => a.$1 == _anchor).firstOrNull ?? anchors.last).$3;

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
          _WithSelected((selected) => PageHeader(
            title: 'شجرة النسب',
            // The first tab of a shorter app has nowhere to go back to.
            onBack: widget.onBack == null && _view == TreeView.trunk
                ? null
                : () {
                    if (!_stepBack()) widget.onBack?.call();
                  },
            subtitle: 'المحدد: ${g.nameOf(selected)}',
            // The five views in one row, then the starts of the chain in one row.
            bottom: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ViewBar(selected: _view, onTap: _setView),
                if (anchors.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  // Equal heights: a long name shrinks on its line, never breaks.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < anchors.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            // The long name gets the room of two, so all three
                            // read at one size.
                            flex: anchors[i].$1 == 'baras' ? 2 : 1,
                            child: _AnchorButton(
                              key: Key('anchor-${anchors[i].$1}'),
                              label: anchors[i].$2,
                              selected:
                                  _view == TreeView.trunk &&
                                  anchorPerson?.id == anchors[i].$3.id,
                              onTap: () => _pickAnchor(anchors[i].$1),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          )),
          Padding(
            padding: const EdgeInsets.all(16),
            child: switch (_view) {
              TreeView.chart => _WithSelected((selected) => _chartBody(g, baras, selected)),
              TreeView.trunk => anchorPerson == null
                  ? _WithSelected((selected) => FullChainView(person: selected))
                  : FullChainView(
                      key: ValueKey(anchorPerson.id),
                      person: anchorPerson,
                      foldAbove: true,
                    ),
              TreeView.lineage => _WithSelected((selected) => _LineageView(
                chain: g.ancestorsUpToKaab(selected.id),
              )),
              TreeView.batn => _WithSelected((selected) => _BatnView(
                person: selected,
                groups: g.childrenByBatn(selected.id),
              )),
              TreeView.full => _WithSelected((selected) => _FullTreeView(
                genealogy: g,
                selectedId: selected.id,
              )),
            },
          ),
        ],
      ),
    );
  }
}

/// The part of the page that follows the selected person, so that choosing a
/// name draws this part again and not the whole chain.
class _WithSelected extends StatelessWidget {
  const _WithSelected(this.builder);
  final Widget Function(Person selected) builder;

  @override
  Widget build(BuildContext context) {
    // Nobody is selected for the moment in which a sign-out empties the tree.
    final selected = context.select<FamilyStore, Person?>((s) => s.selected);
    return selected == null ? const SizedBox.shrink() : builder(selected);
  }
}

/// Vertical timeline from the selected person up to كعب (or to the first name
/// of a line that does not pass through him).
class _LineageView extends StatelessWidget {
  const _LineageView({required this.chain});
  final List<Person> chain;

  @override
  Widget build(BuildContext context) {
    final store = context.read<FamilyStore>();
    final g = store.genealogy;
    return SectionCard(
      title: 'عمود النسب من ${chain.last.id == g.kaab?.id ? g.nameOf(chain.last) : 'الجذر الأعلى'} إلى المحدد',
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
          // Sons and daughters are kept apart: two rows, each with its own heading.
          for (final (title, list) in [
            ('الأبناء', [for (final c in group.children) if (c.gender != Gender.female) c]),
            ('البنات', [for (final c in group.children) if (c.gender == Gender.female) c]),
          ])
            if (list.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (group.children.any((c) => c.gender == Gender.female) &&
                  group.children.any((c) => c.gender != Gender.female))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in list)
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
        ],
      ),
    );
  }
}

/// Descendants tree from كعب and the in-laws' roots, rendered as a flat list so very deep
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
  final _selectedKey = GlobalKey();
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

  List<Person> _roots() => widget.genealogy.shownRoots;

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
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.unfold_less_rounded, size: 18),
                  label: Text('طي الكل', style: AppTheme.naskh(size: 15)),
                  onPressed: () => setState(
                    () => _expanded = {for (final r in _roots()) r.id},
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.my_location_rounded, size: 18),
                  label: Text('المحدد', style: AppTheme.naskh(size: 15)),
                  onPressed: () {
                    setState(() => _expanded = _initialExpanded());
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      final c = _selectedKey.currentContext;
                      if (c == null || !c.mounted) return;
                      Scrollable.ensureVisible(
                        c,
                        alignment: 0.3,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeInOut,
                      );
                    });
                  },
                ),
              ],
            ),
          ),
          for (final (p, depth) in rows) _row(context, p, depth),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Person p, int depth) {
    final kids = widget.genealogy.childrenOf(p.id).length;
    final open = _expanded.contains(p.id);
    final isSelected = p.id == widget.selectedId;
    final indent = (depth < _maxIndent ? depth : _maxIndent) * 14.0;
    return InkWell(
      key: isSelected ? _selectedKey : null,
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

/// One of the three fixed start buttons at the top of the tree tab.
class _AnchorButton extends StatelessWidget {
  const _AnchorButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(
        color: AppColors.gold400.withValues(alpha: selected ? 0 : 0.45),
      ),
    );
    return Material(
      color: selected ? AppColors.gold500 : Colors.white.withValues(alpha: 0.08),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: AppTheme.naskh(
                  size: 15,
                  weight: FontWeight.w800,
                  color: selected ? AppColors.emerald950 : AppColors.gold400,
                  height: 1.3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The five views of the tree tab, side by side in one bar.
class _ViewBar extends StatelessWidget {
  const _ViewBar({required this.selected, required this.onTap});
  final TreeView selected;
  final ValueChanged<TreeView> onTap;

  static const _views = [
    (TreeView.trunk, 'السلسلة', Icons.link_rounded),
    (TreeView.chart, 'المخطط', Icons.account_tree_rounded),
    (TreeView.lineage, 'النسب', Icons.format_list_numbered_rtl_rounded),
    (TreeView.batn, 'البطون', Icons.call_split_rounded),
    (TreeView.full, 'الفروع', Icons.park_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold400.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          for (final (v, label, icon) in _views)
            Expanded(
              child: _ViewTab(
                label: label,
                icon: icon,
                selected: selected == v,
                onTap: () => onTap(v),
              ),
            ),
        ],
      ),
    );
  }
}

class _ViewTab extends StatelessWidget {
  const _ViewTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.emerald950 : Colors.white;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.gold500 : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: selected ? color : AppColors.gold400),
                const SizedBox(height: 2),
                // A label too wide for its fifth of the bar shrinks on its line.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
