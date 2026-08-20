// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/typography.css and
// `Food Manager.dc.html`'s `nameStyle`/`qtyStyle`/`noteStyle`, read
// 2026-08-09.
//
// Font bundling note: the app uses Inter (UI text) and JetBrains Mono
// (numerals only, tabular). Only JetBrains Mono Regular (400) ships today
// (`fonts/JetBrainsMono-Regular.ttf`, family "JetBrainsMono"); Inter isn't
// bundled at all yet and the qty text's 500 weight has no matching mono
// face. Deferred to the full library pass (FR-004/FR-008), not fixed by
// this single-component increment.
library;

import 'package:flutter/painting.dart';

import 'spacing.dart';

class FmTypography {
  const FmTypography._();

  static const String bodyFontFamily = 'Inter';
  static const String numberFontFamily = 'JetBrainsMono';

  /// `nameStyle`: weight 600, -0.1px tracking, sized per density.
  static TextStyle itemName(FmDensity density) => TextStyle(
        fontFamily: bodyFontFamily,
        fontWeight: FontWeight.w600,
        fontSize: FmSpacing.itemRow[density]!.nameSize,
        letterSpacing: -0.1,
        height: 1.3,
      );

  /// `noteStyle`: weight 400, sized per density.
  static TextStyle itemNote(FmDensity density) => TextStyle(
        fontFamily: bodyFontFamily,
        fontWeight: FontWeight.w400,
        fontSize: FmSpacing.itemRow[density]!.noteSize,
        height: 1.4,
      );

  /// `qtyStyle`: mono, tabular figures, weight 500, sized per density
  /// (11 / 11.5 / 12 — the extracted `ItemRow.jsx` hardcodes 12px for
  /// every density; `Food Manager.dc.html`'s `ITEM_SIZES` is the higher
  /// -ranked source and does vary it, so that's what's used here).
  static TextStyle qty(FmDensity density) => TextStyle(
        fontFamily: numberFontFamily,
        fontWeight: FontWeight.w500,
        fontSize: FmSpacing.itemRow[density]!.qtySize,
        height: 1.3,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// The shopping-list screen's category header label — inline styles on
  /// the `<span>` inside `group.headerStyle`'s div, not density-scaled.
  /// Uppercasing is applied by `FmCategoryHeader` (`text-transform` has no
  /// Dart `TextStyle` equivalent).
  static const TextStyle categoryHeader = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 13,
    letterSpacing: 1.2,
  );

  /// The category-management screen's row label (`FmListRow`,
  /// `titleStyle: category`) — spec 010. Derived from the prototype's
  /// category row in the same "derived, not `.prompt.md`-backed" status as
  /// [categoryHeader]/`FmCategoryHeader` — flagged for owner confirmation.
  /// Uppercasing is applied by `FmListRow` in Dart, same precedent as
  /// `FmCategoryHeader`.
  static TextStyle categoryRowName(FmDensity density) => TextStyle(
        fontFamily: bodyFontFamily,
        fontWeight: FontWeight.w700,
        fontSize: FmSpacing.itemRow[density]!.nameSize,
        letterSpacing: 1.2,
        height: 1.3,
      );
}
