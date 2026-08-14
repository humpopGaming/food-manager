// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/colors.css, read
// 2026-08-09. `Food Manager.dc.html` is this project's ground truth for
// every value (see spec's Design Source of Truth hierarchy) — re-read it,
// not just this file, when in doubt.
//
// Supersedes the earlier "Food Manager Design System" project
// (13df384c-a51e-4ef4-8455-c1cfe75883ea), which was generated from a prose
// description rather than the real app and diverged from it. Do not restore
// values from that project.
library;

import 'package:flutter/painting.dart';

/// Design-system color tokens, ported 1:1 from `tokens/colors.css`.
class FmColors {
  const FmColors._();

  // Surfaces
  static const Color canvas = Color(0xFF0B0E11);
  static const Color canvasAlt = Color(0xFF0D1013);
  static const Color surfaceCard = Color(0xFF1E2329);
  static const Color surfaceLocked = Color(0xFF14181C);
  static const Color border = Color(0xFF2B3139);
  static const Color borderSubtle = Color(0xFF1A1F24);

  // Brand + status
  static const Color yellow = Color(0xFFFCD535);
  static const Color green = Color(0xFF1FD07A);
  static const Color greenMuted = Color(0xFF1B3B2C);
  static const Color statusOnline = Color(0xFF0ECB81);
  static const Color red = Color(0xFFF6465D);

  // Text
  static const Color textHi = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFFEAECEF);
  static const Color textTertiary = Color(0xFFC7CCD1);
  static const Color textSecondary = Color(0xFF9AA3AF);
  static const Color textMuted = Color(0xFF707A8A);
  static const Color textFaint = Color(0xFF5A6270);
  static const Color textDisabled = Color(0xFF454B54);
  static const Color checkboxIdleBorder = Color(0xFF3A4048);

  /// Not a named CSS custom property — observed directly in
  /// `Food Manager.dc.html`'s item-row template as the note color once an
  /// item is checked (`noteStyle` when `c` is true). No token in
  /// `tokens/colors.css` covers this exact value; kept as its own named
  /// constant (rather than a literal in `item_row.dart`) so FR-002 still
  /// holds — every visual value resolves to a named token, just one
  /// sourced from the prototype instead of the tokens file.
  static const Color noteCheckedDim = Color(0xFF4E5561);

  /// Checkmark glyph color inside the checked checkbox
  /// (`stroke="#181a20"` in the prototype's inline SVG).
  static const Color checkGlyph = Color(0xFF181A20);
}
