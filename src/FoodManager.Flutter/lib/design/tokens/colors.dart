// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/colors.css, read
// 2026-08-09/2026-08-15. `Food Manager.dc.html` is this project's ground
// truth for every value (see spec's Design Source of Truth hierarchy) —
// re-read it, not just this file, when in doubt.
//
// Supersedes the earlier "Food Manager Design System" project
// (13df384c-a51e-4ef4-8455-c1cfe75883ea), which was generated from a prose
// description rather than the real app and diverged from it. Do not restore
// values from that project.
//
// 2026-08-15 addition: `textStruck` (`#8b95a1`) ported from
// `Food Manager.dc.html`'s `nameStyle` for `item.strike` (a single-tap,
// independent-of-`checked` state — see
// `specs/008-design-system-component-library/extractions/ItemRow.md` §2
// and the new `ShoppingListScreen.md` extraction). It sits between
// `textSecondary` and `textMuted` in the dark ramp; the light value below
// is derived the same way every other light-mode step here was (no
// prototype source for light mode at all, see the note below) — placed
// between the light ramp's `textSecondary`/`textMuted` equivalents.
//
// Light mode (2026-08-15): the prototype defines ONLY a dark palette — no
// light-mode treatment exists anywhere in the design project to trace.
// Owner decision: dark traces 1:1 to the prototype; light is derived here
// following the same design language (surfaces invert luminance, brand/
// status hues are kept but retuned for contrast on a light ground, text
// ramp inverts) since no prototype source exists for it. See spec.md
// Assumptions.
library;

import 'package:flutter/material.dart';

/// One resolved set of design-system colors — either [FmColorScheme.dark]
/// (ported 1:1 from `tokens/colors.css`) or [FmColorScheme.light] (derived,
/// no prototype source — see file header). Registered on [ThemeData] as a
/// [ThemeExtension] so components read colors via `context.fmColors`
/// instead of a hardcoded palette, making every component theme-aware by
/// construction rather than by a later retrofit.
class FmColorScheme extends ThemeExtension<FmColorScheme> {
  const FmColorScheme({
    required this.canvas,
    required this.canvasAlt,
    required this.surfaceCard,
    required this.surfaceLocked,
    required this.border,
    required this.borderSubtle,
    required this.yellow,
    required this.green,
    required this.greenFill,
    required this.greenMuted,
    required this.statusOnline,
    required this.red,
    required this.textHi,
    required this.textPrimary,
    required this.textTertiary,
    required this.textSecondary,
    required this.textMuted,
    required this.textFaint,
    required this.textDisabled,
    required this.checkboxIdleBorder,
    required this.noteCheckedDim,
    required this.checkGlyph,
    required this.textStruck,
    required this.textOnAccent,
  });

  /// Dark theme — ported 1:1 from `tokens/colors.css` (ground truth).
  const FmColorScheme.dark()
      : canvas = const Color(0xFF0B0E11),
        canvasAlt = const Color(0xFF0D1013),
        surfaceCard = const Color(0xFF1E2329),
        surfaceLocked = const Color(0xFF14181C),
        border = const Color(0xFF2B3139),
        borderSubtle = const Color(0xFF1A1F24),
        yellow = const Color(0xFFFCD535),
        green = const Color(0xFF1FD07A),
        // Dark theme is dropped (2026-09-14 check-in — Stitch is
        // light-only) and not being re-tuned; greenFill mirrors green
        // unchanged here.
        greenFill = const Color(0xFF1FD07A),
        greenMuted = const Color(0xFF1B3B2C),
        statusOnline = const Color(0xFF0ECB81),
        red = const Color(0xFFF6465D),
        textHi = const Color(0xFFFFFFFF),
        textPrimary = const Color(0xFFEAECEF),
        textTertiary = const Color(0xFFC7CCD1),
        textSecondary = const Color(0xFF9AA3AF),
        textMuted = const Color(0xFF707A8A),
        textFaint = const Color(0xFF5A6270),
        textDisabled = const Color(0xFF454B54),
        checkboxIdleBorder = const Color(0xFF3A4048),
        noteCheckedDim = const Color(0xFF4E5561),
        checkGlyph = const Color(0xFF181A20),
        textStruck = const Color(0xFF8B95A1),
        // Genuinely the same value in both themes — see `.light()`'s
        // comment. (2026-08-15 critic review: an earlier version of this
        // constructor left dark's value at #181A20 instead, which still
        // cleared 4.5:1 here but contradicted the "same value, doesn't
        // need to flip" comment on the field itself — unified to match.)
        textOnAccent = const Color(0xFF000000);

  /// Light theme — derived (no prototype source). Surfaces invert
  /// luminance (near-white canvas, white card lifted a step above it,
  /// matching the dark palette's card-lifted-above-canvas relationship).
  /// Brand yellow/green/red are darkened slightly off their dark-mode hex
  /// to hold WCAG-legible contrast on a light ground; the text ramp
  /// inverts (near-black primary down to a light-gray disabled step) using
  /// the same number of steps as the dark ramp.
  const FmColorScheme.light()
      : canvas = const Color(0xFFF7F8F9),
        canvasAlt = const Color(0xFFEFF1F3),
        surfaceCard = const Color(0xFFFFFFFF),
        surfaceLocked = const Color(0xFFEDEFF1),
        border = const Color(0xFFD8DCE1),
        borderSubtle = const Color(0xFFE6E9EC),
        yellow = const Color(0xFFB8860A),
        // App redesign (Stitch, spec 014), resolved 2026-09-14 check-in:
        // `green` was a single token doing two conflicting jobs — (a) a
        // FILLED surface with black `textOnAccent` text on top (FmChip
        // selected, FmToast undo bar), needing a light/bright green for
        // WCAG AA 4.5:1 with black text; (b) green text/icon content
        // directly ON a light surface (checkbox fill, checkmarks, borders,
        // FmToast's info icon, etc.), needing a dark enough green for its
        // OWN 3:1+ legibility on white. Stitch's Primary (#3A7D44) covers
        // role (b) — used here for `green`, the identity color seen almost
        // everywhere (checkbox, progress bar, chip border/checkmark icons,
        // category header rule). Stitch's Secondary (#52B788) covers role
        // (a) — split out as `greenFill`, used only where a filled
        // surface carries black text on top (FmChip.dart, FmToast's undo
        // fill) — see those files for the call sites.
        // greenMuted = Stitch's Tertiary (#E8F5E9, was #CDEEDD, a derived
        // wash).
        green = const Color(0xFF3A7D44),
        greenFill = const Color(0xFF52B788),
        greenMuted = const Color(0xFFE8F5E9),
        statusOnline = const Color(0xFF0B9D6B),
        red = const Color(0xFFD8293F),
        textHi = const Color(0xFF0B0E11),
        // Stitch's Neutral token (#1E293B, was the derived #1B1F24).
        textPrimary = const Color(0xFF1E293B),
        textTertiary = const Color(0xFF394049),
        textSecondary = const Color(0xFF5C6570),
        textMuted = const Color(0xFF7A8390),
        textFaint = const Color(0xFF9AA3AF),
        textDisabled = const Color(0xFFB9C0C9),
        checkboxIdleBorder = const Color(0xFFC5CBD2),
        noteCheckedDim = const Color(0xFFA8AFB8),
        checkGlyph = const Color(0xFFFFFFFF),
        textStruck = const Color(0xFF6B7480),
        // Unlike checkGlyph (tuned for icon-scale content on a brand-color
        // fill, which only needs 3:1 non-text contrast and legitimately
        // flips white in light theme), small TEXT set directly on `green`
        // OR `yellow` needs the stricter 4.5:1 WCAG AA bar. White-on-
        // light-green (`checkGlyph` here) measures ~3.97:1 and fails it
        // (FmChip selected-state critic finding, 2026-08-15); white-on-
        // light-yellow measures ~3.25:1 and fails it worse (voice-
        // assistant toggle button critic finding, same day — a second,
        // independent instance of the identical mistake, on a different
        // accent color, that wasn't caught by "reuse the precedent" copying
        // — see `voice_assistant_detail.dart` and
        // `join_shared_list_sheet.dart`'s use of this token instead). Pure
        // black clears both: ~5.28:1 vs light green / ~10.36:1 vs dark
        // green, ~6.45:1 vs light yellow / ~14.71:1 vs dark yellow — all
        // verified via computeLuminance, not hand math. Doesn't need to
        // flip per theme, and doesn't need to flip per accent color either.
        textOnAccent = const Color(0xFF000000);

  // Surfaces
  final Color canvas;
  final Color canvasAlt;
  final Color surfaceCard;
  final Color surfaceLocked;
  final Color border;
  final Color borderSubtle;

  // Brand + status
  final Color yellow;
  final Color green;

  /// A filled surface carrying `textOnAccent` (black) text/icons on top —
  /// e.g. `FmChip`'s selected fill, `FmToast`'s undo bar. Distinct from
  /// [green] (see `.light()`'s doc comment): the two need different
  /// brightness to each clear their own WCAG bar.
  final Color greenFill;
  final Color greenMuted;
  final Color statusOnline;
  final Color red;

  // Text
  final Color textHi;
  final Color textPrimary;
  final Color textTertiary;
  final Color textSecondary;
  final Color textMuted;
  final Color textFaint;
  final Color textDisabled;
  final Color checkboxIdleBorder;
  final Color noteCheckedDim;
  final Color checkGlyph;

  /// `item.strike` name color (`ItemRow.md` §2) — independent of `checked`.
  final Color textStruck;

  /// Small text set directly on `green` OR `yellow` (e.g. a selected
  /// chip's label, a filled button's label) — unlike `checkGlyph`, stays a
  /// fixed dark ink in both themes and both accent colors to clear WCAG's
  /// 4.5:1 small-text bar. See the `.light()` constructor's comment.
  final Color textOnAccent;

  @override
  FmColorScheme copyWith({
    Color? canvas,
    Color? canvasAlt,
    Color? surfaceCard,
    Color? surfaceLocked,
    Color? border,
    Color? borderSubtle,
    Color? yellow,
    Color? green,
    Color? greenFill,
    Color? greenMuted,
    Color? statusOnline,
    Color? red,
    Color? textHi,
    Color? textPrimary,
    Color? textTertiary,
    Color? textSecondary,
    Color? textMuted,
    Color? textFaint,
    Color? textDisabled,
    Color? checkboxIdleBorder,
    Color? noteCheckedDim,
    Color? checkGlyph,
    Color? textStruck,
    Color? textOnAccent,
  }) {
    return FmColorScheme(
      canvas: canvas ?? this.canvas,
      canvasAlt: canvasAlt ?? this.canvasAlt,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceLocked: surfaceLocked ?? this.surfaceLocked,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      yellow: yellow ?? this.yellow,
      green: green ?? this.green,
      greenFill: greenFill ?? this.greenFill,
      greenMuted: greenMuted ?? this.greenMuted,
      statusOnline: statusOnline ?? this.statusOnline,
      red: red ?? this.red,
      textHi: textHi ?? this.textHi,
      textPrimary: textPrimary ?? this.textPrimary,
      textTertiary: textTertiary ?? this.textTertiary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      textFaint: textFaint ?? this.textFaint,
      textDisabled: textDisabled ?? this.textDisabled,
      checkboxIdleBorder: checkboxIdleBorder ?? this.checkboxIdleBorder,
      noteCheckedDim: noteCheckedDim ?? this.noteCheckedDim,
      checkGlyph: checkGlyph ?? this.checkGlyph,
      textStruck: textStruck ?? this.textStruck,
      textOnAccent: textOnAccent ?? this.textOnAccent,
    );
  }

  @override
  FmColorScheme lerp(ThemeExtension<FmColorScheme>? other, double t) {
    if (other is! FmColorScheme) return this;
    return FmColorScheme(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      canvasAlt: Color.lerp(canvasAlt, other.canvasAlt, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceLocked: Color.lerp(surfaceLocked, other.surfaceLocked, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      yellow: Color.lerp(yellow, other.yellow, t)!,
      green: Color.lerp(green, other.green, t)!,
      greenFill: Color.lerp(greenFill, other.greenFill, t)!,
      greenMuted: Color.lerp(greenMuted, other.greenMuted, t)!,
      statusOnline: Color.lerp(statusOnline, other.statusOnline, t)!,
      red: Color.lerp(red, other.red, t)!,
      textHi: Color.lerp(textHi, other.textHi, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      checkboxIdleBorder:
          Color.lerp(checkboxIdleBorder, other.checkboxIdleBorder, t)!,
      noteCheckedDim: Color.lerp(noteCheckedDim, other.noteCheckedDim, t)!,
      checkGlyph: Color.lerp(checkGlyph, other.checkGlyph, t)!,
      textStruck: Color.lerp(textStruck, other.textStruck, t)!,
      textOnAccent: Color.lerp(textOnAccent, other.textOnAccent, t)!,
    );
  }
}

/// Ergonomic accessor: `context.fmColors.canvas` instead of
/// `Theme.of(context).extension<FmColorScheme>()!.canvas`. Falls back to
/// [FmColorScheme.dark] if a component is rendered without [FmAppTheme]
/// (shouldn't happen outside a stray unthemed widget test).
extension FmColorSchemeContext on BuildContext {
  FmColorScheme get fmColors =>
      Theme.of(this).extension<FmColorScheme>() ?? const FmColorScheme.dark();
}
