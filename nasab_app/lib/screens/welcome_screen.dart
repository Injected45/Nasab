import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/auth_store.dart';
import '../theme/app_theme.dart';
import '../widgets/logo.dart';

/// Shown each time the app opens, and after signing in with the WhatsApp code
/// (owner, 2026-12-22 and 2026-12-23): the verse between «بسم الله الرحمن
/// الرحيم» and «صدق الله العظيم», a welcome by the account's name, and who made
/// the app and for whom. Only a welcome: it does nothing but lead into the app,
/// which [AuthGate] keeps loading the tree behind it.
///
/// Drawn in relief (owner, 2026-12-23), and laid out for the screen of an
/// iPhone 16 Pro Max: on another phone everything is the same picture, larger
/// or smaller in step (see [scaleFor]). It never scrolls: all of it is on one
/// screen, and the emblem is a watermark in the middle, behind the words.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onEnter});
  final VoidCallback onEnter;

  /// The verse as the owner sent it, with no reference under it (owner,
  /// 2026-12-22). In his lines only «تطيبيق» and «انتاج» were corrected.
  static const verse =
      '﴿وَجَعَلْنَاكُمْ شُعُوبًا وَقَبَائِلَ لِتَعَارَفُوا إِنَّ أَكْرَمَكُمْ عِنْدَ اللَّهِ أَتْقَاكُمْ إِنَّ اللَّهَ عَلِيمٌ خَبِيرٌ﴾';

  /// The verse in three lines, broken where its pauses are (before each
  /// «إِنَّ»), so no word is left alone on a line.
  static final verseLines = verse.replaceAll(' إِنَّ ', '\nإِنَّ ');

  /// Above the verse and right under it (owner, 2026-12-23).
  static const basmala = 'بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ';
  static const sadaqa = 'صَدَقَ اللَّهُ الْعَظِيمُ';
  static const welcome = 'مرحباً بك في تطبيق نسب';

  /// The words at the bottom as the owner wrote them (2026-12-23), in his
  /// lines; «أبوفراج» is written as one word, as always.
  static const loyalty = 'وفاءً لوالدي وبرًّا به بعد وفاته';
  static const madeBy = 'هذا التطبيق من إعداد وإنتاج';
  static const maker = 'م. المهدي عبدالله محمد أبوفراج';
  static const charity =
      'أقدّمه صدقةً جاريةً عن والدي عبدالله محمد أبوفراج رحمه الله\n'
      'مؤسّس هذه الشجرة المباركة في الأول من مارس عام 1978م\n'
      'وأسأل الله أن يتقبّله ويجعله في ميزان حسناته وأن يجزيه عنّا خير الجزاء.';
  static const prayer = 'فلا تنسوه من صالح دعائكم بالرحمة والمغفرة.';

  /// The screen it is drawn for: an iPhone 16 Pro Max, inside its safe area.
  static const designSize = Size(440, 860);

  /// How much larger or smaller than on [designSize] everything is drawn in a
  /// box of [size]: the whole picture keeps its proportions and fits. Where its
  /// words need more even so (a small phone, large letters), the whole of it
  /// is drawn smaller still: it never scrolls (owner, 2026-12-23).
  static double scaleFor(Size size) =>
      math.min(size.width / designSize.width, size.height / designSize.height).clamp(0.62, 1.2);

  @override
  Widget build(BuildContext context) {
    // Read without `!`: a sign-out empties it while this is still on screen.
    final name = context.select<AuthStore, String>((a) => a.me?.name.trim() ?? '');

    return Scaffold(
      // It opens as the keyboard of the code closes: laid out for the whole
      // screen from the first frame, it does not slide down after it.
      resizeToAvoidBottomInset: false,
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        // The bottom of the safe area stays counted while the keyboard is up,
        // or the scale would change, and the picture move, as it goes down.
        child: SafeArea(
          maintainBottomViewPadding: true,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: LayoutBuilder(
                builder: (context, c) {
                  final s = scaleFor(c.biggest);
                  // Laid out on the whole box; what its words need beyond
                  // it is not scrolled to but drawn smaller, all of it in
                  // step, so the last line is always on the screen.
                  return FittedBox(
                    key: const Key('welcome-fit'),
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: c.maxWidth, maxWidth: c.maxWidth, minHeight: c.maxHeight),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(24 * s, 14 * s, 24 * s, 12 * s),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _Plaque(s: s),
                            _Greeting(s: s, name: name, onEnter: onEnter),
                            _Credit(s: s),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _lightGold = Color(0xFFFFF0B8);
const _darkGold = Color(0xFF8A6415);
const _soft = Color(0xFFD6EBE2);

/// Gold letters in relief: a metal from light to dark down each line, a lit
/// edge above and a dark one below, and a shadow on the ground. In a
/// [RepaintBoundary] of its own, so that the metal is laid on the letters and
/// not on wherever they stand on the screen.
class _GoldText extends StatelessWidget {
  const _GoldText(this.text, {required this.size, required this.s, this.height = 1.5, this.textKey});
  final String text;
  final double size;
  final double s;
  final double height;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(size) * height;
    final metal = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [_lightGold, AppColors.gold400, AppColors.gold600],
      stops: [0.15, 0.55, 0.95],
      tileMode: TileMode.repeated,
    ).createShader(Rect.fromLTWH(0, 0, 1, line));
    return RepaintBoundary(
      child: Text(
        text,
        key: textKey,
        textAlign: TextAlign.center,
        style: AppTheme.naskh(size: size, height: height).copyWith(
          foreground: Paint()..shader = metal,
          shadows: [
            Shadow(color: _lightGold.withValues(alpha: 0.55), offset: Offset(0, -0.7 * s)),
            Shadow(color: const Color(0xFF3B2705), offset: Offset(0, 1.3 * s)),
            Shadow(color: Colors.black.withValues(alpha: 0.5), offset: Offset(0, 3 * s), blurRadius: 6 * s),
          ],
        ),
      ),
    );
  }
}

/// The emblem as a watermark (owner, 2026-12-23): only its lines, in faint
/// gold, with the light ground of the picture taken away.
class _Watermark extends StatelessWidget {
  const _Watermark({required this.size});
  final double size;

  /// Gold everywhere, each point as opaque as it is dark: the ground (about
  /// 240 of 255) is clear, and the ring, the staff and the stones show.
  static const _gain = 2.2;
  static const _engrave = ColorFilter.matrix(<double>[
    0, 0, 0, 0, 0xE7, //
    0, 0, 0, 0, 0xBE, //
    0, 0, 0, 0, 0x5B, //
    -0.2126 * _gain, -0.7152 * _gain, -0.0722 * _gain, 0, 236 * _gain,
  ]);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: Opacity(
          opacity: 0.2,
          child: SizedBox.square(
            key: const Key('welcome-watermark'),
            dimension: size,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(NasabLogo.asset),
                  fit: BoxFit.contain,
                  // On the picture's own points, before its edges are smoothed
                  // into the page: the same filter over a whole layer turned
                  // those edges, half clear, into lines of solid gold.
                  colorFilter: _engrave,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The verse on a raised plaque: a gold rim lit from above, a face that falls
/// from light to dark, a fine line cut inside it, and a shadow under it all.
class _Plaque extends StatelessWidget {
  const _Plaque({required this.s});
  final double s;

  @override
  Widget build(BuildContext context) {
    final r = 24 * s;
    return Container(
      key: const Key('welcome-verse'),
      width: double.infinity,
      padding: EdgeInsets.all(2.6 * s),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_lightGold, AppColors.gold500, _darkGold, AppColors.gold400],
          stops: [0, 0.35, 0.75, 1],
        ),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 30 * s, offset: Offset(0, 16 * s)),
          BoxShadow(color: AppColors.gold400.withValues(alpha: 0.16), blurRadius: 34 * s, spreadRadius: 1 * s),
        ],
      ),
      child: Container(
        padding: EdgeInsets.all(7 * s),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r - 2.6 * s),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1F6E52), AppColors.emerald800, Color(0xFF052A1D)],
          ),
        ),
        // Light falling on the upper part of the face.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r - 2.6 * s),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: const Alignment(0, -0.1),
            colors: [Colors.white.withValues(alpha: 0.12), Colors.white.withValues(alpha: 0)],
          ),
        ),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 14 * s),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(r - 9 * s),
            border: Border.all(color: AppColors.gold400.withValues(alpha: 0.4), width: math.max(1, 1.1 * s)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _GoldText(WelcomeScreen.basmala, size: 23 * s, s: s, height: 1.6),
              SizedBox(height: 4 * s),
              // Smaller rather than broken again on a narrow phone with large
              // letters.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  WelcomeScreen.verseLines,
                  textAlign: TextAlign.center,
                  style: AppTheme.naskh(size: 27 * s, color: Colors.white, height: 1.8).copyWith(
                    shadows: [
                      Shadow(color: Colors.black.withValues(alpha: 0.6), offset: Offset(0, 2 * s), blurRadius: 4 * s),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 4 * s),
              _GoldText(WelcomeScreen.sadaqa, size: 19 * s, s: s, height: 1.6),
            ],
          ),
        ),
      ),
    );
  }
}

/// The welcome by name and the way in.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.s, required this.name, required this.onEnter});
  final double s;
  final String name;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18 * s);
    final mark = 380 * s;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        // The emblem in the middle of the screen, behind the welcome (owner,
        // 2026-12-23: in place of the logo above the verse). It takes no room:
        // the plaque and the credit stand where they would without it.
        Positioned.fill(
          child: OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxWidth: mark,
            maxHeight: mark,
            child: _Watermark(size: mark),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: 18 * s),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                WelcomeScreen.welcome,
                textAlign: TextAlign.center,
                style: AppTheme.brand(context, size: 31 * s, color: Colors.white).copyWith(
                  shadows: [
                    Shadow(color: Colors.black.withValues(alpha: 0.55), offset: Offset(0, 2.5 * s), blurRadius: 5 * s),
                  ],
                ),
              ),
              if (name.isNotEmpty) ...[
                SizedBox(height: 6 * s),
                // A four-part name stays on one line, smaller if need be.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _GoldText('يا $name', size: 26 * s, s: s, height: 1.35, textKey: const Key('welcome-name')),
                ),
              ],
              SizedBox(height: 22 * s),
              // A gold button that stands off the page.
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFF6D886), AppColors.gold500, Color(0xFFA8781F)],
                  ),
                  border: Border.all(color: _lightGold.withValues(alpha: 0.7), width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 16 * s,
                      offset: Offset(0, 8 * s),
                    ),
                  ],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const Key('welcome-enter'),
                    borderRadius: radius,
                    onTap: onEnter,
                    child: SizedBox(
                      width: 250 * s,
                      height: 56 * s,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.login_rounded, size: 24 * s, color: AppColors.emerald950),
                          SizedBox(width: 10 * s),
                          Text(
                            'دخول',
                            style: AppTheme.naskh(size: 21 * s, color: AppColors.emerald950, height: 1.2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Who made the app and for whom, at the bottom of the screen.
class _Credit extends StatelessWidget {
  const _Credit({required this.s});
  final double s;

  @override
  Widget build(BuildContext context) {
    // Never so small that it cannot be read: a narrow phone breaks the line.
    final small = math.max(12.0, 14 * s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 70 * s,
          height: 1.4 * s,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0x00E7BE5B), AppColors.gold400, Color(0x00E7BE5B)]),
          ),
        ),
        SizedBox(height: 12 * s),
        Text(
          WelcomeScreen.loyalty,
          textAlign: TextAlign.center,
          style: TextStyle(color: _soft, fontSize: small + 0.5, height: 1.6),
        ),
        Text(
          WelcomeScreen.madeBy,
          textAlign: TextAlign.center,
          style: TextStyle(color: _soft, fontSize: small, height: 1.6),
        ),
        SizedBox(height: 2 * s),
        _GoldText(WelcomeScreen.maker, size: math.max(16, 20 * s), s: s),
        SizedBox(height: 4 * s),
        Text(
          WelcomeScreen.charity,
          textAlign: TextAlign.center,
          style: TextStyle(color: _soft, fontSize: small, height: 1.65),
        ),
        SizedBox(height: 10 * s),
        _GoldText(WelcomeScreen.prayer, size: math.max(15, 18 * s), s: s),
      ],
    );
  }
}
