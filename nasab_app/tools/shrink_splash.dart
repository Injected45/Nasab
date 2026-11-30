// ignore_for_file: depend_on_referenced_packages
// Rebuilds the Android splash images as ONE small palette PNG each (nodpi)
// instead of the ~7 MB of per-density, per-theme PNGs flutter_native_splash
// writes. Run: dart run tools/shrink_splash.dart
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final res = 'android/app/src/main/res';
  // Pre-Android-12 splash: the logo, centered on the cream background.
  final logo = img.decodeImage(File('assets/images/logo.jpg').readAsBytesSync())!;
  _save(img.copyResize(logo, width: 420, interpolation: img.Interpolation.cubic),
      '$res/drawable-nodpi/splash.png', 96);
  // Android 12+: the padded logo (transparent margin) inside the round mask.
  final padded = img.decodeImage(File('assets/images/logo_padded.png').readAsBytesSync())!;
  _save(img.copyResize(padded, width: 480, interpolation: img.Interpolation.cubic),
      '$res/drawable-nodpi/android12splash.png', 96);
}

void _save(img.Image im, String path, int colors) {
  final q = img.quantize(im, numberOfColors: colors);
  final f = File(path)..createSync(recursive: true);
  f.writeAsBytesSync(img.encodePng(q, level: 9));
  stdout.writeln('$path  ${f.lengthSync()} bytes');
}
