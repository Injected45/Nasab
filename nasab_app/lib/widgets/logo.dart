import 'package:flutter/material.dart';

/// The Nasab Baraas emblem (ring with staff and cloth), from assets.
class NasabLogo extends StatelessWidget {
  const NasabLogo({super.key, this.size = 46});
  final double size;

  static const asset = 'assets/images/logo.jpg';

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.22),
    child: Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    ),
  );
}

/// Faint full-bleed emblem used as the app background.
class NasabBackdrop extends StatelessWidget {
  const NasabBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Positioned.fill(
        child: IgnorePointer(
          child: Center(
            // Faded as it is drawn: an Opacity around it would cost a layer of
            // its own in every frame of every page.
            child: Image.asset(
              NasabLogo.asset,
              width: 420,
              height: 420,
              fit: BoxFit.contain,
              opacity: const AlwaysStoppedAnimation(0.07),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}
