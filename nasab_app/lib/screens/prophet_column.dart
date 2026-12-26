import 'package:flutter/material.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../theme/app_theme.dart';
import '../widgets/gem.dart';
import 'person_chart.dart' show namesCount;

/// What joins محمد «برعاص» to the Prophet ﷺ, on top of «الفروع» (owner,
/// 2026-12-26: «طريقة من خلالها يكون اتصال محمد برعاص بالعمود النبوي الشريف»): a
/// gold shaft from the one to the other, its names folded behind a button, and
/// from برعاص to [head], where the families divide, the names between likewise.
class ProphetColumn extends StatefulWidget {
  const ProphetColumn({super.key, required this.genealogy, required this.head, required this.onOpen});
  final Genealogy genealogy;

  /// The name that stands under the column.
  final Person head;
  final void Function(Person) onOpen;

  /// Whether the account sees the whole line from the Prophet ﷺ to برعاص, and
  /// [head] is on it or under it.
  static bool fits(Genealogy g, Person head) {
    final baras = g.baras;
    return baras != null && g.pathToProphet(baras) != null && g.ancestorsOf(head.id).any((p) => p.id == baras.id);
  }

  @override
  State<ProphetColumn> createState() => _ProphetColumnState();
}

class _ProphetColumnState extends State<ProphetColumn> {
  bool _column = false;
  bool _below = false;

  static const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1.2))];
  static const _lapis = [Color(0xFF1F6FB0), Color(0xFF0B2F52), Color(0xFF06192A)];
  static const _green = [Color(0xFF1E8A64), AppColors.emerald700, AppColors.emerald900];
  static const _teal = [Color(0xFF2AA3A3), Color(0xFF0E5555)];
  static const _violet = [Color(0xFF8A5BC0), Color(0xFF47276F)];

  Widget _shaft(double height) => Center(
    child: Container(
      width: 7,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF9A6A14), Color(0xFFFBE08E), Color(0xFFD4A63A), Color(0xFF9A6A14)],
        ),
      ),
    ),
  );

  Widget _plate(
    Person p, {
    String? text,
    String? sub,
    required List<Color> colors,
    double size = 20,
    double width = 210,
    double radius = 14,
    double rim = 1.6,
    Color ink = Colors.white,
  }) => SizedBox(
    width: width,
    child: Material(
      color: Colors.transparent,
      child: Ink(
        decoration: GemDecoration(colors: colors, radius: radius, rim: rim, pads: false),
        child: InkWell(
          key: ValueKey('column-${p.id}'),
          borderRadius: BorderRadius.circular(radius),
          onTap: () => widget.onOpen(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text ?? p.firstName,
                    maxLines: 1,
                    style: AppTheme.brand(context, size: size, color: ink).copyWith(shadows: _shadow),
                  ),
                ),
                if (sub != null && sub.isNotEmpty)
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 13),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _fold(Key key, String text, bool open, VoidCallback onTap) => Center(
    child: Material(
      color: Colors.transparent,
      child: Ink(
        decoration: const GemDecoration(colors: [AppColors.gold500], radius: 20, pads: false),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: AppTheme.naskh(size: 16, weight: FontWeight.w800, color: AppColors.emerald950),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.emerald950),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// A name on the shaft, with his number from the Prophet ﷺ beside him.
  List<Widget> _step(Person p, int number) => [
    _shaft(9),
    Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              width: 28,
              height: 28,
              margin: const EdgeInsetsDirectional.only(end: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: AppColors.gold500, width: 1.6),
              ),
              child: Text(
                '$number',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.ink900),
              ),
            ),
          ),
        ),
        _plate(p, sub: p.nickname, colors: _green),
        const Expanded(child: SizedBox.shrink()),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final g = widget.genealogy;
    final baras = g.baras;
    final path = baras == null ? null : g.pathToProphet(baras);
    if (baras == null || path == null) return const SizedBox.shrink();
    final prophet = path.last.$1;
    // From the Prophet's child down to the father of برعاص.
    final down = [for (final (p, _) in path.reversed.skip(1)) p];
    // فاطمة stands beside the father of the next name, her husband.
    final daughter = down.length > 1 && down.first.gender == Gender.female ? down.first : null;
    final husband = daughter == null ? null : g.byId(down[1].fatherId);
    // Between برعاص and the name under the column.
    final below = [
      for (final p in g.ancestorsOf(widget.head.id).skip(1).takeWhile((p) => p.id != baras.id)) p,
    ].reversed.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: _plate(
            prophet,
            text: 'محمد ﷺ',
            colors: _lapis,
            size: 34,
            width: 270,
            radius: 30,
            rim: 3,
            ink: const Color(0xFFFFE9A8),
          ),
        ),
        _shaft(14),
        if (down.isNotEmpty)
          _fold(
            const Key('column-fold'),
            'العمود النبوي الشريف • ${namesCount(down.length)}',
            _column,
            () => setState(() => _column = !_column),
          ),
        if (_column) ...[
          if (daughter != null) ...[
            _shaft(9),
            Row(
              children: [
                Expanded(child: _plate(daughter, colors: _violet, width: double.infinity)),
                if (husband != null) ...[
                  Container(
                    width: 34,
                    height: 34,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: const GemDecoration(colors: [AppColors.gold500], radius: 17),
                    child: const Icon(Icons.join_inner_rounded, size: 20, color: AppColors.emerald950),
                  ),
                  Expanded(child: _plate(husband, colors: _teal, width: double.infinity)),
                ],
              ],
            ),
          ],
          for (final (i, p) in down.indexed)
            if (p != daughter) ..._step(p, i + 1),
        ],
        _shaft(14),
        Center(
          child: _plate(
            baras,
            text: 'محمد الملقب برعاص',
            sub: 'الجد الجامع للأشراف البراعصة',
            colors: _green,
            size: 26,
            width: 288,
            radius: 20,
            rim: 3,
            ink: AppColors.gold400,
          ),
        ),
        if (widget.head.id != baras.id) ...[
          _shaft(14),
          if (below.isNotEmpty) ...[
            _fold(
              const Key('column-below'),
              namesCount(below.length),
              _below,
              () => setState(() => _below = !_below),
            ),
            if (_below)
              for (final (i, p) in below.indexed) ..._step(p, down.length + 2 + i),
            _shaft(14),
          ],
        ] else
          const SizedBox(height: 14),
      ],
    );
  }
}
