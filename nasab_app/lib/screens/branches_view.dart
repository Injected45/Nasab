import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/gem.dart';
import 'person_detail_screen.dart';
import 'prophet_column.dart';

/// Lets the tree page step back inside «الفروع» first.
class BranchesBack {
  bool Function()? _handler;

  /// True when there was a branch to go back to.
  bool handle() => _handler?.call() ?? false;
}

/// «الفروع» (owner, 2026-12-26): the families of برعاص, one name at a time. The
/// name stands on top with its numbers, under it a box for every child with
/// offspring of his own, which opens his branch, then the other children.
class BranchesView extends StatefulWidget {
  const BranchesView({super.key, required this.genealogy, required this.selectedId, this.ownId, this.back});
  final Genealogy genealogy;
  final int selectedId;

  /// The person the account is linked to, for «فرعي».
  final int? ownId;
  final BranchesBack? back;

  @override
  State<BranchesView> createState() => _BranchesViewState();
}

class _BranchesViewState extends State<BranchesView> {
  late int _at;

  /// The branches passed on the way, for the back button.
  final _trail = <int>[];
  bool _wholePath = false;

  Genealogy get _g => widget.genealogy;

  /// برعاص, or for an account that does not see him the first name of the
  /// largest line it sees.
  Person? get _root =>
      _g.baras ??
      _g.shownRoots.fold<Person?>(
        null,
        (best, r) => best == null || _g.descendantCount(r.id) > _g.descendantCount(best.id) ? r : best,
      );

  bool _has(int id) => _g.lineChildrenOf(id).isNotEmpty;

  /// From the first name on top down to where the line first divides: the names
  /// between them have one son with offspring each, and stand in the path.
  int _opening() {
    final root = _root;
    if (root == null) return widget.selectedId;
    var at = root.id;
    for (final seen = <int>{}; seen.add(at);) {
      final branches = [for (final c in _g.lineChildrenOf(at)) if (_has(c.id)) c];
      if (branches.length != 1) break;
      at = branches.single.id;
    }
    return at;
  }

  /// Where [id] is seen with his family: his own branch, or his father's when
  /// he has no children. Null for a name that is not under [_root].
  int? _familyOf(int? id) {
    if (id == null) return null;
    final line = _g.ancestorsOf(id);
    if (!line.any((p) => p.id == _root?.id)) return null;
    if (_has(line.first.id) || line.length == 1 || line.first.id == _root?.id) return line.first.id;
    return line[1].id;
  }

  @override
  void initState() {
    super.initState();
    final chosen = widget.selectedId == widget.ownId ? null : _familyOf(widget.selectedId);
    _at = chosen ?? _opening();
    widget.back?._handler = _back;
  }

  @override
  void didUpdateWidget(covariant BranchesView old) {
    super.didUpdateWidget(old);
    // Moved, merged or deleted meanwhile.
    _trail.removeWhere((id) => _g.byId(id) == null);
    if (_g.byId(_at) == null) _at = _opening();
    // A name chosen elsewhere (the search): show him, unless he is here already.
    if (old.selectedId != widget.selectedId && widget.selectedId != _at) {
      final family = _familyOf(widget.selectedId);
      if (family != null && !_g.lineChildrenOf(_at).any((c) => c.id == widget.selectedId)) {
        _trail.add(_at);
        _at = family;
        _wholePath = false;
      }
    }
  }

  @override
  void dispose() {
    widget.back?._handler = null;
    super.dispose();
  }

  void _go(int id) {
    if (id == _at) return;
    setState(() {
      _trail.add(_at);
      _at = id;
      _wholePath = false;
    });
    _showTop();
  }

  bool _back() {
    if (_trail.isEmpty) return false;
    setState(() {
      _at = _trail.removeLast();
      _wholePath = false;
    });
    _showTop();
    return true;
  }

  /// A branch opened from the foot of a long page begins at its own top.
  void _showTop() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final box = context.findRenderObject()! as RenderBox;
    final page = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (page != null && box.localToGlobal(Offset.zero, ancestor: page).dy < 0) {
      Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  });

  void _openCard(Person p) {
    context.read<FamilyStore>().select(p.id);
    openPerson(context, p.id);
  }

  static const _colors = [
    [Color(0xFF3F7BC4), Color(0xFF16386A)],
    [Color(0xFF8A5BC0), Color(0xFF47276F)],
    [Color(0xFFC77D2B), Color(0xFF7A4510)],
    [Color(0xFF2AA3A3), Color(0xFF0E5555)],
    [Color(0xFF17895F), Color(0xFF0A4A35)],
    [Color(0xFF6D7F8F), Color(0xFF2E3A45)],
  ];
  static const _onGem = Color(0xFFFFE9A8);
  static const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1.2))];

  @override
  Widget build(BuildContext context) {
    final head = _g.byId(_at);
    if (head == null) return const SizedBox.shrink();
    final kids = _g.lineChildrenOf(head.id);
    final branches = [for (final k in kids) if (_has(k.id)) k];
    final sons = [for (final k in kids) if (!_has(k.id) && k.gender == Gender.male) k];
    final daughters = [for (final k in kids) if (!_has(k.id) && k.gender != Gender.male) k];
    final own = _familyOf(widget.ownId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _path(head)),
            if (own != null) ...[const SizedBox(width: 8), _ownButton(own)],
          ],
        ),
        const SizedBox(height: 10),
        if (head.id == _opening() && ProphetColumn.fits(_g, head))
          ProphetColumn(genealogy: _g, head: head, onOpen: _openCard),
        _head(head, kids),
        if (branches.isNotEmpty) _title('الفروع'),
        for (final (i, p) in branches.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _branch(p, _colors[i % _colors.length]),
          ),
        if (sons.isNotEmpty) ...[_title(branches.isEmpty ? 'الأبناء' : 'بقية الأبناء'), _names(sons)],
        if (daughters.isNotEmpty) ...[_title('البنات'), _names(daughters)],
      ],
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(text, style: AppTheme.brand(context, size: 20, color: AppColors.emerald800)),
  );

  Widget _ownButton(int family) => Material(
    color: Colors.transparent,
    child: Ink(
      decoration: const GemDecoration(colors: [AppColors.gold500], radius: 20, pads: false),
      child: InkWell(
        key: const Key('branches-own'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => _go(family),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.my_location_rounded, size: 17, color: AppColors.emerald950),
              const SizedBox(width: 5),
              Text('فرعي', style: AppTheme.naskh(size: 15, weight: FontWeight.w800, color: AppColors.emerald950)),
            ],
          ),
        ),
      ),
    ),
  );

  /// From برعاص to the name on top, each a way back to his branch. A long one
  /// shows its first name and its last two until its dots are tapped.
  Widget _path(Person head) {
    final line = <Person>[];
    for (final p in _g.ancestorsOf(head.id)) {
      line.insert(0, p);
      if (p.id == _root?.id) break;
    }
    final short = line.length > 4 && !_wholePath;
    final shown = short ? [line.first, ...line.sublist(line.length - 2)] : line;
    Widget step(String text, Color color, VoidCallback? onTap, {Key? key}) => InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
        child: Text(text, style: AppTheme.naskh(size: 15, weight: FontWeight.w800, color: color, height: 1.4)),
      ),
    );
    const arrow = Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.gold600);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, p) in shown.indexed) ...[
          if (i > 0) arrow,
          if (i == 1 && short) ...[
            step('…', AppColors.gold600, () => setState(() => _wholePath = true), key: const Key('branches-path-all')),
            arrow,
          ],
          step(
            p.id == _g.baras?.id ? 'برعاص' : p.firstName,
            p.id == head.id ? AppColors.ink900 : AppColors.emerald700,
            p.id == head.id ? null : () => _go(p.id),
            key: ValueKey('branches-path-${p.id}'),
          ),
        ],
      ],
    );
  }

  Widget _count(String label, int n) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20)),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label ', style: const TextStyle(color: Color(0xFFE9EFEA), fontSize: 13)),
          TextSpan(
            text: '$n',
            style: const TextStyle(color: AppColors.gold400, fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
  );

  /// The numbers of a branch. No living name recorded says little, so 0 is not
  /// written.
  List<Widget> _counts(Person p) {
    final living = _g.livingUnder(p.id);
    return [_count('الذرية', _g.descendantCount(p.id)), if (living > 0) _count('الأحياء', living)];
  }

  /// One line, smaller where the name is long.
  Widget _name(Person p, TextStyle style, {AlignmentGeometry alignment = Alignment.center}) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(p.firstName, maxLines: 1, style: style.copyWith(shadows: _shadow)),
  );

  Widget _box({
    required Key key,
    required GemDecoration gem,
    required VoidCallback onTap,
    required Widget child,
  }) => Material(
    color: Colors.transparent,
    child: Ink(
      decoration: gem,
      child: InkWell(key: key, borderRadius: BorderRadius.circular(gem.radius), onTap: onTap, child: child),
    ),
  );

  Widget _head(Person p, List<Person> kids) {
    final sons = kids.where((k) => k.gender == Gender.male).length;
    return _box(
      key: ValueKey('branches-head-${p.id}'),
      gem: const GemDecoration(
        colors: [Color(0xFF1E8A64), AppColors.emerald700, AppColors.emerald900],
        radius: 20,
        rim: 2.4,
        pads: false,
      ),
      onTap: () => _openCard(p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          children: [
            _name(p, AppTheme.brand(context, size: 32)),
            Text(
              _g.shownNasabOf(p.id, limit: 4),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 13.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                if (sons > 0) _count('الأبناء', sons),
                if (kids.length > sons) _count('البنات', kids.length - sons),
                if (kids.isNotEmpty) ..._counts(p),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _branch(Person p, List<Color> colors) => _box(
    key: ValueKey('branch-${p.id}'),
    gem: GemDecoration(colors: colors, radius: 16, rim: p.id == widget.ownId ? 3 : 1.6, pads: false),
    onTap: () => _go(p.id),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _name(
                  p,
                  AppTheme.brand(context, size: 24, color: Colors.white),
                  alignment: AlignmentDirectional.centerStart,
                ),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: _counts(p)),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('branch-card-${p.id}'),
            tooltip: 'البطاقة',
            onPressed: () => _openCard(p),
            icon: const Icon(Icons.badge_outlined, color: _onGem, size: 24),
          ),
          const Icon(Icons.chevron_right_rounded, color: _onGem, size: 30),
        ],
      ),
    ),
  );

  /// The children with no offspring here, three in a row, more on a wide page.
  Widget _names(List<Person> people) => LayoutBuilder(
    builder: (_, box) {
      final inRow = (box.maxWidth / 110).floor().clamp(2, 6);
      final width = (box.maxWidth - 8 * (inRow - 1)) / inRow;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final p in people) SizedBox(width: width - 0.01, child: _leaf(p))],
      );
    },
  );

  Widget _leaf(Person p) {
    final rim = p.id == widget.ownId ? 3.0 : 1.6;
    final ended = _g.hasEnded(p);
    return _box(
      key: ValueKey(ended ? 'ended-${p.id}' : 'name-${p.id}'),
      gem: ended
          ? EndedGem(rim: rim, pads: false)
          : GemDecoration(
              colors: p.gender == Gender.male
                  ? const [Color(0xFF3683D6), Color(0xFF0A2A57)]
                  : const [Color(0xFFC9668F), Color(0xFF6B1F45)],
              rim: rim,
              pads: false,
            ),
      onTap: () => _openCard(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
        child: _name(p, AppTheme.naskh(size: 18, weight: FontWeight.w800, color: Colors.white)),
      ),
    );
  }
}
