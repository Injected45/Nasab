import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../state/ui_memory.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/gem.dart';
import '../widgets/page_header.dart';
import 'documents_screen.dart';
import 'branches_view.dart';
import 'person_detail_screen.dart';
import 'person_chart.dart';
import 'person_search.dart';

enum TreeView { chart, trunk, lineage, batn, full }

/// Lets the shell ask the tree tab to step back inside itself first.
class TreeBackController {
  bool Function()? _handler;

  /// True when the tree consumed the back press (it left a sub-view).
  bool handle() => _handler?.call() ?? false;

  VoidCallback? _toTop;

  /// Back up to the header, where «بحث» and «الوثائق» are.
  void toTop() => _toTop?.call();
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

  final _branches = BranchesBack();

  /// Back inside the tree: from a branch to the one before it, then any sub-view
  /// returns to the default (trunk) view.
  bool _stepBack() {
    if (_view == TreeView.trunk) return false;
    if (_view == TreeView.full && _branches.handle()) return true;
    _setView(TreeView.trunk);
    return true;
  }

  void _scrollToTop() {
    _userScrolled = true;
    if (!_scroll.hasClients) return;
    _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._handler = _stepBack;
    widget.controller?._toTop = _scrollToTop;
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
    widget.controller?._toTop = null;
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
    final owner = context.select<AuthStore, String?>((a) => a.me?.name) ?? 'نسب برعاص';
    final ownId = context.select<AuthStore, int?>((a) => a.me?.linkedPersonId);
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
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _WithSelected((selected) => PageHeader(
            // Whose app this is, as the administration registered him (owner,
            // 2026-12-26).
            title: owner,
            titleSize: 24,
            longTitle: true,
            // The five views in one row, then the starts of the chain in one row,
            // then the search and the documents.
            bottom: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ViewBar(
                  selected: _view,
                  onTap: _setView,
                  // His own name is already beside the logo.
                  person: selected.id == ownId ? null : g.nameOf(selected),
                  // The first tab of a shorter app has nowhere to go back to.
                  onBack: widget.onBack == null && _view == TreeView.trunk
                      ? null
                      : () {
                          if (!_stepBack()) widget.onBack?.call();
                        },
                ),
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
                            // By the length of the names; the Prophet's ﷺ is
                            // written larger.
                            flex: switch (anchors[i].$1) { 'baras' => 9, 'prophet' => 7, _ => 4 },
                            child: _AnchorButton(
                              prophet: anchors[i].$1 == 'prophet',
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
                const SizedBox(height: 10),
                const _ToolsRow(),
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
              TreeView.full => _WithSelected((selected) => BranchesView(
                genealogy: g,
                selectedId: selected.id,
                ownId: ownId,
                back: _branches,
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
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        child: Ink(
                          decoration: g.hasEnded(chain[i])
                              ? const EndedGem(pads: false)
                              : GemDecoration(
                                  colors: [i == 0 ? AppColors.emerald100 : AppColors.sand50],
                                  rim: 0,
                                  pads: false,
                                ),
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
                                              style: g.hasEnded(chain[i])
                                                  ? AppTheme.naskh(size: 18, color: Colors.white)
                                                  : AppTheme.naskh(size: 18),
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
                                            color: g.hasEnded(chain[i]) ? Colors.white : AppColors.ink500,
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
                        )),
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

  static Widget _gem(bool ended, Widget chip) =>
      DecoratedBox(
        decoration: ended
            ? const EndedGem(radius: 99, rim: 1.4)
            : const GemDecoration(colors: [AppColors.emerald100], radius: 99, rim: 0),
        child: chip,
      );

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
                    _gem(g.hasEnded(c), ActionChip(
                  avatar: PersonAvatar(c, size: 24),
                  backgroundColor: Colors.transparent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  label: Text(
                    '${g.nameOf(c)} (${c.birthYear == null ? 'سنة غير محددة' : Person.formatYear(c.birthYear)})',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: g.hasEnded(c) ? Colors.white : null,
                      shadows: g.hasEnded(c) ? EndedGem.nameShadow : null,
                    ),
                  ),
                  onPressed: () {
                    store.select(c.id);
                    openPerson(context, c.id);
                  },
                )),
                ],
              ),
            ],
        ],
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
    this.prophet = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// The Prophet's ﷺ, unlike any other (owner, 2026-12-26): the lapis blue and
  /// gold of his banner, chosen or not.
  final bool prophet;

  Widget _prophetButton() => DecoratedBox(
    // Chosen: a halo of gold around it, and a wider rim.
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      boxShadow: selected ? [BoxShadow(color: AppColors.gold400.withValues(alpha: 0.75), blurRadius: 10)] : null,
    ),
    child: Material(
      color: Colors.transparent,
      child: Ink(
        decoration: GemDecoration(
          colors: const [Color(0xFF1F6FB0), Color(0xFF0B2F52), Color(0xFF06192A)],
          radius: 22,
          rim: selected ? 3 : 1.6,
          pads: false,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTheme.naskh(
                    size: 20,
                    weight: FontWeight.w800,
                    color: const Color(0xFFFFE9A8),
                    height: 1.3,
                  ).copyWith(shadows: const [Shadow(color: Color(0xCC020A14), blurRadius: 3, offset: Offset(0, 1.2))]),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (prophet) return _prophetButton();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    // Raised like the boxes of the branches (owner, 2026-12-26): green, and
    // gold when chosen.
    return Material(
      color: Colors.transparent,
      shape: shape,
      child: Ink(
        decoration: GemDecoration(
          colors: selected
              ? const [AppColors.gold500]
              : const [Color(0xFF1E8A64), AppColors.emerald700, AppColors.emerald900],
          radius: 12,
          pads: false,
        ),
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
      )),
    );
  }
}

/// «بحث» and «الوثائق» in the header (owner, 2026-12-26: floating over the page
/// they covered the names under them): part of the page, over nothing.
class _ToolsRow extends StatelessWidget {
  const _ToolsRow();

  @override
  Widget build(BuildContext context) {
    Widget tool(String key, String label, IconData icon, Widget Function() page) => Expanded(
      child: OutlinedButton.icon(
        key: Key(key),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page())),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.gold400,
          backgroundColor: Colors.white.withValues(alpha: 0.08),
          side: BorderSide(color: AppColors.gold400.withValues(alpha: 0.45)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          minimumSize: const Size(0, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        icon: Icon(icon, size: 20),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: AppTheme.naskh(size: 15, weight: FontWeight.w800, color: AppColors.gold400, height: 1.3),
          ),
        ),
      ),
    );
    return Row(
      children: [
        tool('tree-search', 'بحث', Icons.search_rounded, () => const TreeSearchScreen()),
        const SizedBox(width: 6),
        tool('tree-documents', 'الوثائق', Icons.history_edu_rounded, () => const DocumentsScreen()),
      ],
    );
  }
}

/// The five views of the tree tab, side by side in one bar, under its title.
class _ViewBar extends StatelessWidget {
  const _ViewBar({required this.selected, required this.onTap, required this.person, this.onBack});
  final TreeView selected;

  /// The name the views are about, when it is not the account's own.
  final String? person;
  final ValueChanged<TreeView> onTap;

  /// Here and not beside the logo, so that the name has the whole line.
  final VoidCallback? onBack;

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
      child: Column(
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(10, onBack == null ? 4 : 0, onBack == null ? 10 : 0, onBack == null ? 6 : 0),
            child: Row(
              children: [
                Text('شجرة النسب', maxLines: 1, style: AppTheme.brand(context, size: 19)),
                const SizedBox(width: 12),
                Expanded(
                  child: person == null ? const SizedBox.shrink() : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      'المحدد: $person',
                      maxLines: 1,
                      style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                if (onBack != null) ...[const SizedBox(width: 4), HeaderBackButton(onPressed: onBack!)],
              ],
            ),
          ),
          Row(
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
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Ink(
            decoration: selected
                ? const GemDecoration(colors: [AppColors.gold500], radius: 12, rim: 0, lift: false)
                : null,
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
