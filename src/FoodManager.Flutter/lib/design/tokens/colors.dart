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
//
// 2026-09-18 SUPERSEDED: the "dark traces 1:1 to the prototype" line above
// no longer describes `.dark()`. The app's redesign moved to the Stitch
// "Botanical Market & Pantry" system for light mode (see that constructor's
// own comments) and Stitch later published a matching dark system,
// "Botanical Nocturne" — `.dark()` now traces to that instead of the
// original pre-Stitch prototype. See `.dark()`'s own doc comment.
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
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.surfaceContainerLowest,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.outlineVariant,
    required this.errorContainer,
    required this.tertiary,
    required this.tertiaryContainer,
    required this.onTertiary,
    required this.onTertiaryContainer,
    required this.secondary,
    required this.primaryFixed,
    required this.onPrimaryFixed,
    required this.primaryFixedDim,
    required this.secondaryFixed,
    required this.onSecondaryFixed,
    required this.surfaceContainerHigh,
    required this.tertiaryFixed,
    required this.onTertiaryFixed,
    required this.surfaceContainerHighest,
    required this.onPrimaryFixedVariant,
    required this.secondaryFixedDim,
    required this.surfaceVariant,
  });

  /// Resolves to [dark] or [light] for the given [Brightness] — the one
  /// place callers that only have a `Brightness` (not a `BuildContext`
  /// already carrying the extension) should reach for instead of
  /// duplicating the `brightness == Brightness.dark ? ... : ...` check.
  static FmColorScheme resolve(Brightness brightness) =>
      brightness == Brightness.dark ? const FmColorScheme.dark() : const FmColorScheme.light();

  /// Dark theme — "Botanical Nocturne", Stitch's dedicated dark design
  /// system for this project (`mcp__stitch__list_design_systems`, pulled
  /// 2026-09-18), not a re-tune of the old pre-Stitch dark palette this
  /// replaces. M3-named fields below are ported 1:1 from its
  /// `designMd`/`namedColors` token dump (the same underscored M3 field
  /// names `.light()` above sources from, e.g. `primary_container`,
  /// `surface_container_highest`) — note the token dump has a decoy
  /// hyphenated `surface-container-highest: #2c3f35` alongside the real
  /// underscored `surface_container_highest: #303632`; the underscored one
  /// is the M3-canonical value used here, matching how `.light()` was
  /// sourced. The legacy ad hoc fields (`canvas`, `green`, `textPrimary`,
  /// etc. — pre-dating the M3 set) are mapped onto Botanical Nocturne's own
  /// custom surface/text/accent tokens and component spec (checkbox/button
  /// literal hex values called out in its `styleGuidelines`) by matching
  /// role, not name — e.g. `checkGlyph` isn't an M3 field, but the style
  /// guide states the checked checkbox glyph is `#121814`, so that's what's
  /// used here. `textFaint`/`textDisabled`/`noteCheckedDim` have no direct
  /// source (same situation `.light()`'s header note describes for its own
  /// full palette) — derived by continuing the surrounding ramp.
  const FmColorScheme.dark()
      : canvas = const Color(0xFF18221C), // surface-canvas
        canvasAlt = const Color(0xFF121814), // surface-base
        surfaceCard = const Color(0xFF1F2D25), // surface-card
        surfaceLocked = const Color(0xFF0A100C), // surface_container_lowest
        border = const Color(0xFF2D3F34), // border-subtle
        borderSubtle = const Color(0xFF171D19), // surface_container_low
        yellow = const Color(0xFFE6C35C), // secondary / accent-honey
        green = const Color(0xFF76DB8C), // primary (bright, for on-dark legibility)
        greenFill = const Color(0xFF52B76C), // primary_container / styleguide primary button fill
        greenMuted = const Color(0xFF1D3827), // badge-produce-bg
        statusOnline = const Color(0xFF73DBA1), // tertiary / accent-mint
        red = const Color(0xFFFFB4AB), // error
        textHi = const Color(0xFFF1F5F2), // text-primary
        textPrimary = const Color(0xFFDEE4DD), // on-surface
        textTertiary = const Color(0xFFBECABC), // on-surface-variant
        textSecondary = const Color(0xFF9BB3A3), // text-secondary
        textMuted = const Color(0xFF688070), // text-muted
        textFaint = const Color(0xFF536557), // derived, between text-muted and outline-variant
        textDisabled = const Color(0xFF3F4A3F), // outline-variant
        checkboxIdleBorder = const Color(0xFF3D5244), // styleguide: unchecked checkbox border
        noteCheckedDim = const Color(0xFF7A9186), // derived, between text-secondary and text-muted
        checkGlyph = const Color(0xFF121814), // styleguide: checked checkbox glyph
        textStruck = const Color(0xFF688070), // styleguide: completed-row text
        // Styleguide: primary/secondary button label color (`#121814`) —
        // stays a fixed dark ink like `.light()`'s value, just a different
        // one (this theme's own deep-charcoal ink, not pure black).
        textOnAccent = const Color(0xFF121814),
        primary = const Color(0xFF76DB8C),
        onPrimary = const Color(0xFF003916),
        primaryContainer = const Color(0xFF52B76C),
        secondaryContainer = const Color(0xFF856A01),
        onSecondaryContainer = const Color(0xFFFFEFCA),
        surfaceContainerLowest = const Color(0xFF0A100C),
        surfaceContainerLow = const Color(0xFF171D19),
        surfaceContainer = const Color(0xFF1B211D),
        onSurface = const Color(0xFFDEE4DD),
        onSurfaceVariant = const Color(0xFFBECABC),
        outline = const Color(0xFF889487),
        outlineVariant = const Color(0xFF3F4A3F),
        errorContainer = const Color(0xFF93000A),
        tertiary = const Color(0xFF73DBA1),
        tertiaryContainer = const Color(0xFF4DB680),
        onTertiary = const Color(0xFF003921),
        onTertiaryContainer = const Color(0xFF004327),
        secondary = const Color(0xFFE6C35C),
        primaryFixed = const Color(0xFF92F8A6),
        onPrimaryFixed = const Color(0xFF00210A),
        primaryFixedDim = const Color(0xFF76DB8C),
        secondaryFixed = const Color(0xFFFFE08A),
        onSecondaryFixed = const Color(0xFF241A00),
        surfaceContainerHigh = const Color(0xFF252B27),
        tertiaryFixed = const Color(0xFF8FF8BC),
        onTertiaryFixed = const Color(0xFF002111),
        surfaceContainerHighest = const Color(0xFF303632),
        onPrimaryFixedVariant = const Color(0xFF005324),
        secondaryFixedDim = const Color(0xFFE6C35C),
        surfaceVariant = const Color(0xFF303632);

  /// Light theme — derived (no prototype source). Surfaces invert
  /// luminance (near-white canvas, white card lifted a step above it,
  /// matching the dark palette's card-lifted-above-canvas relationship).
  /// Brand yellow/green/red are darkened slightly off their dark-mode hex
  /// to hold WCAG-legible contrast on a light ground; the text ramp
  /// inverts (near-black primary down to a light-gray disabled step) using
  /// the same number of steps as the dark ramp.
  const FmColorScheme.light()
      // 2026-09-17 (Shopping List design QA): real Stitch `background`/
      // `surface` token (both `#f9f9ff`, source-verified via
      // `shopping-list.html`'s own `tailwind-config` dump), replacing the
      // pre-Stitch derived `#F7F8F9` — visibly the wrong shade next to
      // Stitch's own screens once compared side by side. `canvas` has no
      // other live call site to regress (`FmListRow`'s non-`cardStyle`
      // branch and the widgetbook preview are the only others, neither
      // reachable from a shipped screen).
      : canvas = const Color(0xFFF9F9FF),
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
        //
        // 2026-09-15 (STITCH-HANDOVER.md): the real Stitch-generated source
        // (pulled via the `stitch` MCP, not a screenshot) shows #3A7D44 is
        // actually Stitch's `primary-container` token, not `primary` —
        // real `primary` is the darker #1F642E. Corrected here; every
        // existing `green` call site (checkbox border, progress bar,
        // category rule, etc.) now resolves to the real primary green.
        green = const Color(0xFF1F642E),
        greenFill = const Color(0xFF52B788),
        greenMuted = const Color(0xFFE8F5E9),
        statusOnline = const Color(0xFF0B9D6B),
        // 2026-09-15 (STITCH-HANDOVER.md §2): real Stitch `error` token,
        // replacing the earlier derived #D8293F.
        red = const Color(0xFFBA1A1A),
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
        // Stitch M3 token set (STITCH-HANDOVER.md §2), source-verified
        // 2026-09-15 via the real Stitch-generated `shopping-list.html`'s
        // `tailwind-config` (not a screenshot). Additive alongside the
        // pre-existing ad hoc names above rather than a renaming pass —
        // `green`/`greenFill`/`checkGlyph`/etc. keep their existing call
        // sites; these new fields are used where Stitch's real markup uses
        // a token these names don't cover (secondary-container checkbox
        // fill, surface-container-* pills/badges, on-surface-variant text).
        primary = const Color(0xFF1F642E),
        onPrimary = const Color(0xFFFFFFFF),
        // STITCH-HANDOVER.md §7/§8 (Edit Item Drawer): real Stitch
        // `primary-container` token, source-verified via
        // `edit-item-drawer.html`'s own `tailwind-config` dump — the Save
        // Changes button's fill (`bg-primary-container text-on-primary`).
        primaryContainer = const Color(0xFF3A7D44),
        secondaryContainer = const Color(0xFF92F7C3),
        onSecondaryContainer = const Color(0xFF00734D),
        surfaceContainerLowest = const Color(0xFFFFFFFF),
        surfaceContainerLow = const Color(0xFFF0F3FF),
        surfaceContainer = const Color(0xFFE7EEFF),
        onSurface = const Color(0xFF111C2D),
        onSurfaceVariant = const Color(0xFF40493F),
        outline = const Color(0xFF707A6E),
        outlineVariant = const Color(0xFFC0C9BC),
        errorContainer = const Color(0xFFFFDAD6),
        // STITCH-HANDOVER.md §3.2: the List Options popover's Settings row
        // uses `tertiary` for its icon tint — not covered by any existing
        // token. Source-verified via `context-menu.html`'s own
        // `tailwind-config` dump.
        tertiary = const Color(0xFF4E5A51),
        tertiaryContainer = const Color(0xFF667269),
        onTertiary = const Color(0xFFFFFFFF),
        onTertiaryContainer = const Color(0xFFEAF7EB),
        // STITCH-HANDOVER.md §6 (Share List Sheet): real Stitch M3 tokens,
        // source-verified 2026-09-15 via `share-list.html`'s own
        // `tailwind-config` dump (identical token set to `shopping-list.html`
        // — see §1's caveat that not every screen shares one system, but
        // these two do). `secondary` tints the "Text/SMS" quick-share icon;
        // the `*Fixed` family tints the copy-code chip and the collaborator
        // avatars.
        secondary = const Color(0xFF006C48),
        primaryFixed = const Color(0xFFABF4AE),
        onPrimaryFixed = const Color(0xFF002107),
        primaryFixedDim = const Color(0xFF90D794),
        secondaryFixed = const Color(0xFF92F7C3),
        onSecondaryFixed = const Color(0xFF002113),
        surfaceContainerHigh = const Color(0xFFDEE8FF),
        // STITCH-HANDOVER.md §9/§10 (Manage Categories): real Stitch M3
        // tokens, source-verified via `manage-categories.html`'s own
        // `tailwind-config` dump. `tertiaryFixed` tints one of the
        // reorderable category rows' icon badges (rotating decorative
        // colors, no per-category persisted color in the data model);
        // `surfaceContainerHighest` is the "Aisle Sequence" count pill.
        tertiaryFixed = const Color(0xFFD9E6DA),
        onTertiaryFixed = const Color(0xFF131E17),
        surfaceContainerHighest = const Color(0xFFD8E3FB),
        // STITCH-HANDOVER.md §17/§18 (Settings): real Stitch M3 tokens,
        // source-verified via `settings.html`'s own `tailwind-config` dump.
        // `onPrimaryFixedVariant` tints the Alexa "Connected" pill's text;
        // `secondaryFixedDim`/`surfaceVariant` are decorative row-density
        // preview swatches only (no real content behind them).
        onPrimaryFixedVariant = const Color(0xFF07521F),
        secondaryFixedDim = const Color(0xFF75DAA8),
        surfaceVariant = const Color(0xFFD8E3FB),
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

  // Stitch M3 token set (see `.light()`'s comment).
  final Color primary;
  final Color onPrimary;

  /// Edit Item Drawer (STITCH-HANDOVER.md §7/§8): the Save Changes button's
  /// fill — Stitch's real `primary-container` token, distinct from
  /// [primary] (the darker identity green used almost everywhere else).
  final Color primaryContainer;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color surfaceContainerLowest;
  final Color surfaceContainerLow;
  final Color surfaceContainer;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outline;
  final Color outlineVariant;
  final Color errorContainer;
  final Color tertiary;
  final Color tertiaryContainer;
  final Color onTertiary;
  final Color onTertiaryContainer;

  // Share List Sheet (STITCH-HANDOVER.md §6) additions.
  final Color secondary;
  final Color primaryFixed;
  final Color onPrimaryFixed;
  final Color primaryFixedDim;
  final Color secondaryFixed;
  final Color onSecondaryFixed;
  final Color surfaceContainerHigh;

  // Manage Categories (STITCH-HANDOVER.md §9/§10) additions.
  final Color tertiaryFixed;
  final Color onTertiaryFixed;
  final Color surfaceContainerHighest;

  // Settings (STITCH-HANDOVER.md §17/§18) additions.
  final Color onPrimaryFixedVariant;
  final Color secondaryFixedDim;
  final Color surfaceVariant;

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
    Color? primary,
    Color? onPrimary,
    Color? primaryContainer,
    Color? secondaryContainer,
    Color? onSecondaryContainer,
    Color? surfaceContainerLowest,
    Color? surfaceContainerLow,
    Color? surfaceContainer,
    Color? onSurface,
    Color? onSurfaceVariant,
    Color? outline,
    Color? outlineVariant,
    Color? errorContainer,
    Color? tertiary,
    Color? tertiaryContainer,
    Color? onTertiary,
    Color? onTertiaryContainer,
    Color? secondary,
    Color? primaryFixed,
    Color? onPrimaryFixed,
    Color? primaryFixedDim,
    Color? secondaryFixed,
    Color? onSecondaryFixed,
    Color? surfaceContainerHigh,
    Color? tertiaryFixed,
    Color? onTertiaryFixed,
    Color? surfaceContainerHighest,
    Color? onPrimaryFixedVariant,
    Color? secondaryFixedDim,
    Color? surfaceVariant,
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
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      secondaryContainer: secondaryContainer ?? this.secondaryContainer,
      onSecondaryContainer: onSecondaryContainer ?? this.onSecondaryContainer,
      surfaceContainerLowest:
          surfaceContainerLowest ?? this.surfaceContainerLowest,
      surfaceContainerLow: surfaceContainerLow ?? this.surfaceContainerLow,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      onSurface: onSurface ?? this.onSurface,
      onSurfaceVariant: onSurfaceVariant ?? this.onSurfaceVariant,
      outline: outline ?? this.outline,
      outlineVariant: outlineVariant ?? this.outlineVariant,
      errorContainer: errorContainer ?? this.errorContainer,
      tertiary: tertiary ?? this.tertiary,
      tertiaryContainer: tertiaryContainer ?? this.tertiaryContainer,
      onTertiary: onTertiary ?? this.onTertiary,
      onTertiaryContainer: onTertiaryContainer ?? this.onTertiaryContainer,
      secondary: secondary ?? this.secondary,
      primaryFixed: primaryFixed ?? this.primaryFixed,
      onPrimaryFixed: onPrimaryFixed ?? this.onPrimaryFixed,
      primaryFixedDim: primaryFixedDim ?? this.primaryFixedDim,
      secondaryFixed: secondaryFixed ?? this.secondaryFixed,
      onSecondaryFixed: onSecondaryFixed ?? this.onSecondaryFixed,
      surfaceContainerHigh: surfaceContainerHigh ?? this.surfaceContainerHigh,
      tertiaryFixed: tertiaryFixed ?? this.tertiaryFixed,
      onTertiaryFixed: onTertiaryFixed ?? this.onTertiaryFixed,
      surfaceContainerHighest: surfaceContainerHighest ?? this.surfaceContainerHighest,
      onPrimaryFixedVariant: onPrimaryFixedVariant ?? this.onPrimaryFixedVariant,
      secondaryFixedDim: secondaryFixedDim ?? this.secondaryFixedDim,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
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
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryContainer: Color.lerp(primaryContainer, other.primaryContainer, t)!,
      secondaryContainer:
          Color.lerp(secondaryContainer, other.secondaryContainer, t)!,
      onSecondaryContainer:
          Color.lerp(onSecondaryContainer, other.onSecondaryContainer, t)!,
      surfaceContainerLowest: Color.lerp(
          surfaceContainerLowest, other.surfaceContainerLowest, t)!,
      surfaceContainerLow:
          Color.lerp(surfaceContainerLow, other.surfaceContainerLow, t)!,
      surfaceContainer: Color.lerp(surfaceContainer, other.surfaceContainer, t)!,
      onSurface: Color.lerp(onSurface, other.onSurface, t)!,
      onSurfaceVariant:
          Color.lerp(onSurfaceVariant, other.onSurfaceVariant, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineVariant: Color.lerp(outlineVariant, other.outlineVariant, t)!,
      errorContainer: Color.lerp(errorContainer, other.errorContainer, t)!,
      tertiary: Color.lerp(tertiary, other.tertiary, t)!,
      tertiaryContainer:
          Color.lerp(tertiaryContainer, other.tertiaryContainer, t)!,
      onTertiary: Color.lerp(onTertiary, other.onTertiary, t)!,
      onTertiaryContainer:
          Color.lerp(onTertiaryContainer, other.onTertiaryContainer, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      primaryFixed: Color.lerp(primaryFixed, other.primaryFixed, t)!,
      onPrimaryFixed: Color.lerp(onPrimaryFixed, other.onPrimaryFixed, t)!,
      primaryFixedDim: Color.lerp(primaryFixedDim, other.primaryFixedDim, t)!,
      secondaryFixed: Color.lerp(secondaryFixed, other.secondaryFixed, t)!,
      onSecondaryFixed:
          Color.lerp(onSecondaryFixed, other.onSecondaryFixed, t)!,
      surfaceContainerHigh:
          Color.lerp(surfaceContainerHigh, other.surfaceContainerHigh, t)!,
      tertiaryFixed: Color.lerp(tertiaryFixed, other.tertiaryFixed, t)!,
      onTertiaryFixed: Color.lerp(onTertiaryFixed, other.onTertiaryFixed, t)!,
      surfaceContainerHighest:
          Color.lerp(surfaceContainerHighest, other.surfaceContainerHighest, t)!,
      onPrimaryFixedVariant:
          Color.lerp(onPrimaryFixedVariant, other.onPrimaryFixedVariant, t)!,
      secondaryFixedDim: Color.lerp(secondaryFixedDim, other.secondaryFixedDim, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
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
