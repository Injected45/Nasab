import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A box like a polished stone in its own colours: raised and glossy
/// (owner, 2026-12-26, first for the red of [EndedGem], then «جميع الحاويات في
/// التطبيق بجميع الوانها … بنفس طريقة … اللون الاحمر … كلا بلونها»). [colors]
/// are the box's own, from top to bottom; the light and the shade over them are
/// white and a darker tone of the same, so no colour changes.
///
/// It has no stars of light: the owner had them taken off every box (2026-12-26).
/// A [Decoration], so that every kind of box on the pages and the cards can wear
/// it.
class GemDecoration extends Decoration {
  const GemDecoration({
    required this.colors,
    this.stops,
    this.radius = 14,
    this.rim = 1.6,
    this.rimColor,
    this.lift = true,
    this.pads = true,
  });

  final List<Color> colors;
  final List<double>? stops;
  final double radius;

  /// The edge, in polished gold unless [rimColor] is given; 0 where the box
  /// draws its own.
  final double rim;
  final Color? rimColor;

  /// The shadow under the box.
  final bool lift;

  /// Whether a [Container] keeps its child inside the edge, as it does with the
  /// border of a [BoxDecoration].
  final bool pads;

  @override
  EdgeInsetsGeometry get padding => pads ? EdgeInsets.all(rim) : EdgeInsets.zero;

  @override
  bool get isComplex => true;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => Path()..addRRect(_shape(rect, radius));

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      _shape(Offset.zero & size, radius).contains(position);

  static RRect _shape(Rect r, double radius) =>
      RRect.fromRectAndRadius(r, Radius.circular(math.min(radius, r.shortestSide / 2)));

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _GemPainter(this);

  @override
  bool operator ==(Object other) =>
      other is GemDecoration &&
      other.runtimeType == runtimeType &&
      _same(other.colors, colors) &&
      other.radius == radius &&
      other.rim == rim &&
      other.rimColor == rimColor &&
      other.lift == lift &&
      other.pads == pads;

  static bool _same(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(colors), radius, rim, rimColor, lift, pads);
}

/// The box of a deceased person whose line ended ([Genealogy.endedLines]): a
/// bright red ruby (owner, 2026-12-26: «الاحمر اريده بشكل اجمل ومتلألئ ثلاثي
/// الأبعاد»).
class EndedGem extends GemDecoration {
  const EndedGem({super.radius, super.rim, super.lift, super.pads})
    : super(
        colors: const [Color(0xFFFF4B3E), Color(0xFFFF1717), AppColors.endedRed, Color(0xFFA80008)],
        stops: const [0, 0.32, 0.62, 1],
      );

  /// Under white letters on the stone, so that they stay easy to read.
  static const nameShadow = [Shadow(color: Color(0xCC4A0000), blurRadius: 3, offset: Offset(0, 1.2))];
}

class _GemPainter extends BoxPainter {
  _GemPainter(this.gem);
  final GemDecoration gem;

  static const _gold = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFF3C4), Color(0xFFD4A63A), Color(0xFFFBE08E), Color(0xFF9A6A14), Color(0xFFF6D77F)],
    stops: [0, 0.28, 0.5, 0.75, 1],
  );

  // A darker tone of the stone, for shade, and a lighter one, for the light in it.
  late final Color _deep = Color.lerp(gem.colors.last, Colors.black, 0.6)!;
  late final Color _bright = Color.lerp(gem.colors.first, Colors.white, 0.3)!;

  /// The red is bright enough to stay red under strong light. Any other colour
  /// is lit more softly, or it would look paler than it is.
  late final bool _ruby = gem is EndedGem;

  /// A pale stone takes stronger light and softer shade.
  late final bool _pale = gem.colors.first.computeLuminance() > 0.5;

  static Paint _shaded(Gradient g, Rect r) => Paint()..shader = g.createShader(r);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & (configuration.size ?? Size.zero);
    if (rect.isEmpty) return;
    final outer = GemDecoration._shape(rect, gem.radius);
    if (gem.lift) {
      // Close under the box: the tree clips its rows, and a wide glow would show
      // square corners.
      canvas.drawRRect(
        outer.shift(const Offset(0, 2)),
        Paint()
          ..color = _deep.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
      );
    }
    if (gem.rim > 0) {
      canvas.drawRRect(outer, gem.rimColor == null ? _shaded(_gold, rect) : (Paint()..color = gem.rimColor!));
    }

    final stone = outer.deflate(gem.rim);
    final r = stone.outerRect;
    final h = r.height;
    canvas
      ..save()
      ..clipRRect(stone);
    final colors = gem.colors;
    canvas.drawRect(
      r,
      colors.length == 1
          ? (Paint()..color = colors.single)
          : _shaded(
              LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: gem.stops),
              r,
            ),
    );

    // Light that went through the stone and gathers at its foot.
    canvas.drawRect(
      r,
      _shaded(
        RadialGradient(
          center: const Alignment(0, 1.15),
          radius: 1,
          colors: _ruby
              ? [_bright.withValues(alpha: 0.6), _bright.withValues(alpha: 0)]
              : [gem.colors.first.withValues(alpha: 0.22), gem.colors.first.withValues(alpha: 0)],
        ),
        Rect.fromCenter(center: r.center, width: r.width * 0.8, height: h),
      ),
    );

    // The cut: slanting planes at both ends, a light one beside a dark one.
    void plane(double x, double w, double slant, Color c) => canvas.drawPath(
      Path()
        ..moveTo(r.left + x + slant, r.top)
        ..lineTo(r.left + x + slant + w, r.top)
        ..lineTo(r.left + x + w, r.bottom)
        ..lineTo(r.left + x, r.bottom)
        ..close(),
      Paint()..color = c,
    );
    final cut = h * 0.42;
    final light = _pale ? 2.0 : (_ruby ? 1.0 : 0.7);
    plane(r.width * 0.10, h * 0.34, cut, Colors.white.withValues(alpha: 0.18 * light));
    plane(r.width * 0.10 + h * 0.42, h * 0.10, cut, Colors.white.withValues(alpha: 0.14 * light));
    plane(r.width * 0.90 - h * 0.75, h * 0.22, cut, Colors.white.withValues(alpha: 0.12 * light));
    plane(r.width * 0.90 - h * 0.45, h * 0.40, cut, _deep.withValues(alpha: _pale ? 0.05 : 0.12));

    // The raised edge: lit from above, in shade below. Three thin lines, each
    // fainter than the one outside it, instead of a blur, which is slow to draw.
    final edge = math.min(5.0, h * 0.11);
    final shade = _pale ? 0.3 : 0.7;
    final rimLight = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: 0.7),
        Colors.white.withValues(alpha: 0.2),
        _deep.withValues(alpha: 0.2),
        _deep.withValues(alpha: shade),
      ],
      stops: const [0, 0.4, 0.6, 1],
    );
    for (final (i, alpha) in const [(0, 1.0), (1, 0.6), (2, 0.25)]) {
      canvas.drawRRect(
        stone.deflate(edge * (i + 0.5) / 3),
        _shaded(rimLight, r)
          ..color = Colors.black.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = edge / 3 + 0.3,
      );
    }

    // The polish on the upper half.
    final sheen = Rect.fromLTRB(r.left + edge * 1.4, r.top + edge * 0.7, r.right - edge * 1.4, r.top + h * 0.45);
    if (!sheen.isEmpty) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(sheen, Radius.circular(math.min(stone.tlRadiusX, sheen.height * 0.6))),
        _shaded(
          LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: _pale ? 0.75 : (_ruby ? 0.5 : 0.36)),
              Colors.white.withValues(alpha: _ruby ? 0.06 : 0.02),
            ],
          ),
          sheen,
        ),
      );
    }
    canvas.restore();
  }
}
