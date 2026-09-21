// App-level ThemeData built from design tokens (spec 008). This is the
// single place `FmColorScheme` gets attached to a `ThemeData` as a
// `ThemeExtension` — components never construct colors themselves, they
// read `context.fmColors`. `lib/main.dart` wires both `theme`/`darkTheme`
// to these so the app follows the system theme; the Widgetbook catalog
// uses the same two via its `ThemeAddon` so the exact ThemeData under test
// is the exact ThemeData the app ships.
library;

import 'package:flutter/material.dart';

import 'tokens/colors.dart';
import 'tokens/typography.dart';

class FmAppTheme {
  const FmAppTheme._();

  static ThemeData dark() => _build(const FmColorScheme.dark(), Brightness.dark);

  static ThemeData light() =>
      _build(const FmColorScheme.light(), Brightness.light);

  /// [dark] or [light] for the given [brightness] — for the many call
  /// sites (dialogs/sheets routed onto the app-root `Navigator`'s overlay,
  /// which escapes any page-level `Theme` ancestor — see
  /// `FmColorSchemeContext`'s fallback doc comment) that need to pick a
  /// theme without already having a `BuildContext` themed correctly.
  static ThemeData of(Brightness brightness) => brightness == Brightness.dark ? dark() : light();

  static ThemeData _build(FmColorScheme colors, Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: colors.canvas,
      fontFamily: FmTypography.bodyFontFamily,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.green,
        onPrimary: colors.checkGlyph,
        secondary: colors.yellow,
        onSecondary: colors.textHi,
        error: colors.red,
        onError: colors.textHi,
        surface: colors.surfaceCard,
        onSurface: colors.textPrimary,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.green,
        selectionColor: colors.green.withValues(alpha: 0.35),
        selectionHandleColor: colors.green,
      ),
      extensions: [colors],
    );
  }
}
