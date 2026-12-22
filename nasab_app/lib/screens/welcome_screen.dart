import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/auth_store.dart';
import '../theme/app_theme.dart';
import '../widgets/logo.dart';

/// Shown once after signing in with the WhatsApp code, before the app
/// (owner, 2026-12-22): the verse, a welcome by the account's name, and who
/// made the app. Only a welcome: it does nothing but lead into the app, which
/// [AuthGate] keeps loading the tree behind it.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onEnter});
  final VoidCallback onEnter;

  /// The verse as the owner sent it. Its reference below was added here, and
  /// in his lines only «تطيبيق» and «انتاج» were corrected.
  static const verse =
      '﴿وَجَعَلْنَاكُمْ شُعُوبًا وَقَبَائِلَ لِتَعَارَفُوا إِنَّ أَكْرَمَكُمْ عِنْدَ اللَّهِ أَتْقَاكُمْ إِنَّ اللَّهَ عَلِيمٌ خَبِيرٌ﴾';
  static const verseRef = '[الحجرات: 13]';

  /// The verse in three lines, broken where its pauses are (before each
  /// «إِنَّ»), so no word is left alone on a line.
  static final verseLines = verse.replaceAll(' إِنَّ ', '\nإِنَّ ');
  static const welcome = 'مرحباً بك في تطبيق نسب';
  static const madeBy = 'هذا العمل من إنتاج';
  static const maker = 'م. المهدي عبدالله محمد أبوفراج';
  static const charity = 'صدقة جارية على روح والدي';
  static const prayer = 'أسألكم الدعاء له';

  @override
  Widget build(BuildContext context) {
    // Read without `!`: a sign-out empties it while this is still on screen.
    final name = context.select<AuthStore, String>((a) => a.me?.name.trim() ?? '');
    const soft = Color(0xFFD6EBE2);

    final greeting = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const NasabLogo(size: 70),
        const SizedBox(height: 20),
        Container(
          key: const Key('welcome-verse'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.gold400.withValues(alpha: 0.55)),
          ),
          child: Column(
            children: [
              // Smaller rather than broken again on a narrow phone with
              // large letters.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  verseLines,
                  textAlign: TextAlign.center,
                  style: AppTheme.naskh(size: 22, color: Colors.white, height: 1.85),
                ),
              ),
              const SizedBox(height: 6),
              const Text(verseRef, style: TextStyle(color: AppColors.gold400, fontSize: 12.5)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          welcome,
          textAlign: TextAlign.center,
          style: AppTheme.brand(context, size: 26, color: Colors.white),
        ),
        if (name.isNotEmpty) ...[
          const SizedBox(height: 8),
          // A four-part name stays on one line, smaller if need be, so the
          // credit below fits on the screen.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('يا $name', key: const Key('welcome-name'), style: AppTheme.brand(context, size: 23)),
          ),
        ],
        const SizedBox(height: 22),
        SizedBox(
          width: 220,
          child: FilledButton.icon(
            key: const Key('welcome-enter'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
            ),
            onPressed: onEnter,
            icon: const Icon(Icons.login_rounded),
            label: const Text('دخول'),
          ),
        ),
      ],
    );

    final credit = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 16),
        Container(width: 56, height: 1.2, color: AppColors.gold400.withValues(alpha: 0.6)),
        const SizedBox(height: 12),
        const Text(madeBy, style: TextStyle(color: soft, fontSize: 12.5)),
        const SizedBox(height: 2),
        Text(maker, textAlign: TextAlign.center, style: AppTheme.naskh(size: 17, color: AppColors.gold400)),
        const SizedBox(height: 4),
        const Text(
          '$charity\n$prayer',
          textAlign: TextAlign.center,
          style: TextStyle(color: soft, fontSize: 13, height: 1.6),
        ),
      ],
    );

    return Scaffold(
      // It opens as the keyboard of the code closes: laid out for the whole
      // screen from the first frame, it does not slide down after it.
      resizeToAvoidBottomInset: false,
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              // The greeting in the middle and the credit at the bottom of the
              // screen; on a small phone with large letters it scrolls. Laid
              // out, not measured beforehand: a measure counts the shrunk
              // lines at full size and pushed the credit off the screen.
              child: LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: c.maxHeight),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [const SizedBox.shrink(), greeting, credit],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
