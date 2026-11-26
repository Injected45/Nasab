import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class AppColors {
  static const emerald950 = Color(0xFF052319);
  static const emerald900 = Color(0xFF083828);
  static const emerald800 = Color(0xFF0C4D37);
  static const emerald700 = Color(0xFF116649);
  static const emerald100 = Color(0xFFE6F4EE);
  static const mint = Color(0xFF34D399);
  static const gold600 = Color(0xFFB88A28);
  static const gold500 = Color(0xFFD4A63A);
  static const gold400 = Color(0xFFE7BE5B);
  static const gold100 = Color(0xFFFBF4E2);
  static const sand50 = Color(0xFFF8F7F3);
  static const sand100 = Color(0xFFF1EFE9);
  static const ink900 = Color(0xFF12201A);
  static const ink700 = Color(0xFF394D44);
  static const ink500 = Color(0xFF687B72);
  static const border = Color(0xFFE2DFD5);
  static const danger = Color(0xFFB42318);
  static const dangerBg = Color(0xFFFEF3F2);

  static const heroGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [emerald950, emerald800],
  );
  static const goldGradient = LinearGradient(colors: [Color(0xFFF0CB69), Color(0xFFB88824)]);
}

abstract final class AppTheme {
  /// Disabled in tests to avoid network font fetching.
  static bool useGoogleFonts = true;

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.emerald800,
        primary: AppColors.emerald800,
        onPrimary: Colors.white,
        secondary: AppColors.gold500,
        onSecondary: AppColors.emerald950,
        surface: AppColors.sand50,
        onSurface: AppColors.ink900,
        error: AppColors.danger,
      ),
      scaffoldBackgroundColor: AppColors.sand50,
    );
    final text = useGoogleFonts ? GoogleFonts.cairoTextTheme(base.textTheme) : base.textTheme;
    final body = text.apply(bodyColor: AppColors.ink900, displayColor: AppColors.emerald900);

    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return base.copyWith(
      textTheme: body,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.emerald900,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: body.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: body.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: rounded,
          foregroundColor: AppColors.emerald800,
          side: const BorderSide(color: AppColors.border),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.emerald700, width: 1.6),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.emerald100,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => body.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: s.contains(WidgetState.selected) ? AppColors.emerald800 : AppColors.ink500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? AppColors.emerald800 : AppColors.ink500,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.emerald950,
        contentTextStyle: body.bodyMedium?.copyWith(color: AppColors.gold400, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.gold500),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: AppColors.emerald800,
          selectedForegroundColor: Colors.white,
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    );
  }

  static TextStyle brand(BuildContext context, {double size = 24, Color color = AppColors.gold400}) {
    final style = TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w700, height: 1.2);
    return useGoogleFonts ? GoogleFonts.amiri(textStyle: style) : style;
  }
}
