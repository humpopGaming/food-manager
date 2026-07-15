import 'package:flutter/material.dart';

/// Colors ported 1:1 from `Resources/Styles/Colors.xaml` (dark theme,
/// mint-green accent brutalist design system).
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF1FD07A);
  static const Color primaryDark = Color(0xFF159A5C);
  static const Color onAccentText = Color(0xFF181A20);
  static const Color accentYellow = Color(0xFFFCD535);
  static const Color danger = Color(0xFFF6465D);
  static const Color addDisabled = Color(0xFF1B3B2C);

  static const Color appBackground = Color(0xFF0B0E11);
  static const Color surfaceCard = Color(0xFF1E2329);
  static const Color surfaceRaised = Color(0xFF14181C);
  static const Color surfaceSunken = Color(0xFF0D1013);
  static const Color borderStrong = Color(0xFF2B3139);
  static const Color borderSubtle = Color(0xFF1A1F24);

  static const Color textPrimary = Color(0xFFEAECEF);
  static const Color textSecondary = Color(0xFF9AA3AF);
  static const Color textMuted = Color(0xFF707A8A);
  static const Color textStruck = Color(0xFF8B95A1);
  static const Color textFaint = Color(0xFF5A6270);
  static const Color textFaintest = Color(0xFF454B54);

  static const Color gray300 = Color(0xFF3A4048);
}

/// Family name for the bundled JetBrains Mono font (quantities/units/version).
const String monoFont = 'JetBrainsMono';

ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.appBackground,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.primary,
      onPrimary: AppColors.onAccentText,
      surface: AppColors.appBackground,
      error: AppColors.danger,
    ),
    fontFamily: 'Roboto',
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.primary,
      selectionColor: AppColors.primary,
    ),
  );
}
