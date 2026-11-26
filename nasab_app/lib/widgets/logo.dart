import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The Nasab Baraas emblem, ported from the prototype's inline SVG
/// (120×120 viewBox: rounded tile, hexagon, golden trunk, mint shoots).
class NasabLogo extends StatelessWidget {
  const NasabLogo({super.key, this.size = 46});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _LogoPainter()),
      );
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120, size.height / 120);
    const full = Rect.fromLTWH(0, 0, 120, 120);
    final gold = AppColors.goldGradient.createShader(full);

    final tile = RRect.fromRectAndRadius(const Rect.fromLTWH(4, 4, 112, 112), const Radius.circular(28));
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF083828), Color(0xFF041C14)],
        ).createShader(full),
    );
    canvas.drawRRect(tile, Paint()..shader = gold..style = PaintingStyle.stroke..strokeWidth = 3);

    final hex = Path()
      ..moveTo(60, 18)
      ..lineTo(90, 34)
      ..lineTo(90, 74)
      ..lineTo(60, 102)
      ..lineTo(30, 74)
      ..lineTo(30, 34)
      ..close();
    canvas.drawPath(hex, Paint()..color = const Color(0x14D4A63A));
    canvas.drawPath(hex, Paint()..shader = gold..style = PaintingStyle.stroke..strokeWidth = 2.2);

    Paint stroke(double w, {Color? color}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..shader = color == null ? gold : null
      ..color = color ?? Colors.black;

    canvas.drawLine(const Offset(60, 88), const Offset(60, 44), stroke(4.2));
    Path q(double x0, double y0, double cx, double cy, double x1, double y1) =>
        Path()..moveTo(x0, y0)..quadraticBezierTo(cx, cy, x1, y1);
    canvas.drawPath(q(60, 66, 42, 56, 36, 42), stroke(3));
    canvas.drawPath(q(60, 66, 78, 56, 84, 42), stroke(3));
    canvas.drawPath(q(60, 52, 47, 38, 45, 27), stroke(2.6, color: AppColors.mint));
    canvas.drawPath(q(60, 52, 73, 38, 75, 27), stroke(2.6, color: AppColors.mint));

    canvas.drawCircle(const Offset(60, 24), 4.5, Paint()..shader = gold);
    canvas.drawCircle(const Offset(36, 41), 3.5, Paint()..color = AppColors.mint);
    canvas.drawCircle(const Offset(84, 41), 3.5, Paint()..color = AppColors.mint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
