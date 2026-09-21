// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/typography.css and
// `Food Manager.dc.html`'s `nameStyle`/`qtyStyle`/`noteStyle`, read
// 2026-08-09.
//
// Font bundling note: the app uses Inter (UI text) and JetBrains Mono
// (numerals only, tabular). Inter ships as static TTFs for weights 400/500
// /600/700 (`fonts/Inter-*.ttf`, family "Inter"; sourced from the official
// rsms/inter v4.1 release, SIL OFL 1.1 — see `fonts/Inter-LICENSE.txt`).
// JetBrains Mono ships as static TTFs for the weights actually referenced
// below — 400 (`fonts/JetBrainsMono-Regular.ttf`), 500 (`-Medium.ttf`, used
// by `qty`), and 700 (`-Bold.ttf`, used by `shareCodeDisplay`); family
// "JetBrainsMono", sourced from the official JetBrains/JetBrainsMono v2.304
// release, SIL OFL 1.1 — see `fonts/JetBrainsMono-LICENSE.txt`. 600 has no
// current caller and is intentionally not bundled (YAGNI).
library;

import 'package:flutter/painting.dart';

import 'spacing.dart';

class FmTypography {
  const FmTypography._();

  // App redesign (Stitch, spec 014): Plus Jakarta Sans replaces Inter as the
  // single body/headline/label family across every screen the redesign
  // touches, starting with the Shopping List screen. Inter stays bundled
  // (see pubspec.yaml) until every remaining `Fm*` caller has been
  // redesigned, per docs/adr/0004's deprecate-in-place approach.
  static const String bodyFontFamily = 'PlusJakartaSans';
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

  /// `Food Manager.dc.html`'s Categories-management row `nameStyle`:
  /// weight 700, `1.2px` tracking, sized per density (12/12.5/13, the
  /// `ITEM_SIZES[..].catName` column). Uppercasing is applied by
  /// `FmCategoryRow` itself (`text-transform` has no `TextStyle`
  /// equivalent), same convention as [categoryHeader].
  static TextStyle categoryName(FmDensity density) => TextStyle(
        fontFamily: bodyFontFamily,
        fontWeight: FontWeight.w700,
        fontSize: FmSpacing.itemRow[density]!.catNameSize,
        letterSpacing: 1.2,
      );

  /// The shopping-list screen's category header label — inline styles on
  /// the `<span>` inside `group.headerStyle`'s div, not density-scaled.
  /// Uppercasing is applied by `FmCategoryHeader` (`text-transform` has no
  /// Dart `TextStyle` equivalent).
  // STITCH-HANDOVER.md §2.3: real Stitch markup's `text-headline-sm`
  // (18px/24 line-height/600 weight, no letter-spacing) — sized for a
  // title-case label, not the earlier small/bold/spaced-out uppercase look.
  static const TextStyle categoryHeader = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 18,
    height: 24 / 18,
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

  /// `FmCategoryHeader`'s optional active-item count pill (STITCH-HANDOVER.md
  /// §2.3: real Stitch markup's `text-label-sm`, plain body font — not
  /// mono/JetBrains, and no longer a bare number). Color (`onSurfaceVariant`)
  /// applied by the caller.
  static const TextStyle categoryHeaderCount = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 11,
    letterSpacing: 0.3,
  );

  /// `FmListsHomeEmptyState`'s title ("No lists yet") — `Food Manager.
  /// dc.html`'s Lists Home `noLists` block, `26px`/`w700`/`-0.6px`
  /// tracking. Distinct from the shopping-list screen's own (larger,
  /// `40px`) empty-state title — not reused, different element.
  static const TextStyle listsHomeEmptyTitle = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 26,
    letterSpacing: -0.6,
    height: 1.1,
  );

  /// `FmListsHomeEmptyState`'s subtitle, `14px`/`w400`.
  static const TextStyle listsHomeEmptySubtitle = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 1.3,
  );

  /// `FmAddListBar`'s floating field label ("Name"), `11px`/`w400`.
  static const TextStyle addBarLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 11,
  );

  /// `FmAddListBar`'s input text, `16px`/`w600`.
  static const TextStyle addBarInput = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 16,
  );

  /// `--fm-number-hero` (`tokens/typography.css`: "share-code display, 6px
  /// letter-spacing") — `FmShareListSheet`'s 5-digit code, mono/tabular,
  /// `32px`/`w700`/`6px` tracking. Color is applied by the caller (the
  /// placeholder-vs-revealed states use different colors — see
  /// `specs/008-design-system-component-library/extractions/
  /// ShareListSheet.md` §2/§6). JetBrainsMono Bold (700) is bundled (see
  /// this file's header), so `w700` resolves to a real bold face rather
  /// than a synthesized one.
  /// The shopping-list screen's own empty-state title ("Nothing to
  /// grab."), `40px`/`w700`/`-1px` tracking. Distinct from
  /// [listsHomeEmptyTitle] (26px) — confirmed two different prototype
  /// blocks (`isEmpty` vs `noLists`), not a shared style.
  static const TextStyle shoppingEmptyTitle = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 40,
    letterSpacing: -1,
    height: 1.1,
  );

  /// "Everything's grabbed." all-done notice, `14px`/`w400`. Color applied
  /// by the caller (`textMuted`).
  static const TextStyle allDoneNotice = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 14,
  );

  /// Checked-items section toggle label, `14px`/`w600`.
  static const TextStyle checkedSectionLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 14,
  );

  /// Auto-delete notice under the expanded checked section, `12px`/`w400`/
  /// `0.2px` tracking.
  static const TextStyle checkedNotice = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 12,
    letterSpacing: 0.2,
  );

  /// Add-item bar's quantity field input, `20px`/`w700`, center-aligned
  /// (alignment applied by the caller). Normal type stack, not mono/number
  /// — a deliberate owner override (spec 015, US3 Clarifications) of the
  /// source Add Bar spec's `jetbrains_mono`; tabular figures kept so
  /// digits don't shift width as they change.
  static const TextStyle addBarQtyInput = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 20,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// `FmEditItemSheet`'s name/note plain input fields (`editInputFieldStyle`)
  /// and quantity/unit floating inputs (`floatingInputStyle`) — both
  /// `15px`/`w400`. Color applied by the caller (differs for hint vs. value
  /// text, same convention as every other field style in this library).
  static const TextStyle editItemFieldInput = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 15,
  );

  /// `FmEditItemSheet`'s floating field labels ("QUANTITY"/"UNIT"/"Note"),
  /// `floatingLabelStyle`: `10px`/`w700`/`0.5px` tracking, uppercase
  /// (applied by the caller — no `TextStyle` equivalent).
  static const TextStyle editItemFieldLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 10,
    letterSpacing: 0.5,
    height: 1,
  );

  /// `FmEditItemSheet`'s stepper glyphs ("−"/"+"), `stepBtnStyle`:
  /// `20px`/`w700`.
  static const TextStyle editItemStepperGlyph = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 20,
    height: 1,
  );

  /// `FmEditItemSheet`'s "More options" row label, `moreOptionsLabelStyle`:
  /// `11px`/`w700`/`1.2px` tracking, uppercase (applied by the caller).
  static const TextStyle editItemMoreOptionsLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    letterSpacing: 1.2,
  );

  /// `FmChip`, from `components/core/Chip.jsx`: `11px`/`w600`.
  static const TextStyle chipLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 11,
    height: 1,
  );

  static const TextStyle shareCodeDisplay = TextStyle(
    fontFamily: numberFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 32,
    height: 1.1,
    letterSpacing: 6,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// `FmSettingsRow`'s label — `Food Manager.dc.html`'s settings-screen rows
  /// (`15px`/`w500`) and `Food Manager.dc.html`'s `itemSizeOptions` row
  /// builder (`labelStyle`: `15px`, `w600` when `selected`). Weight is
  /// applied by the caller via [FontWeight] since it varies with the row's
  /// `selected` state; color likewise (`colors.textPrimary`/`textSecondary`/
  /// `red` for danger) — see `specs/008-design-system-component-library/
  /// extractions/SettingsScreen.md` §1/§2.
  static const TextStyle settingsRowLabel = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 15,
  );

  /// `FmSettingsRow`'s read-only mono value (e.g. "Version" → app version),
  /// `components/settings/SettingsRow.jsx`: mono, `14px`/`w600`, tabular.
  /// Color (`colors.yellow`) applied by the caller.
  static const TextStyle settingsRowValue = TextStyle(
    fontFamily: numberFontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// `FmSettingsRow`'s trailing muted label next to a chevron
  /// (`selectedDeleteLabel`/`selectedSizeLabel`, `font-size:14px`). Color
  /// (`colors.textMuted`) applied by the caller.
  static const TextStyle settingsRowTrailingText = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 14,
  );

  /// `FmSettingsGroup`'s eyebrow label — `12px`/`w700`/`1.2px` tracking,
  /// uppercase (applied by the widget, no `TextStyle` equivalent — same
  /// convention as `categoryName`/`categoryHeader`). Color
  /// (`colors.textMuted`) applied by the caller.
  static const TextStyle settingsEyebrow = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
  );

  /// `FmSettingsGroup`'s optional description line under the eyebrow —
  /// `13px`/`w400`, `line-height:1.5`. Not sourced from the prototype
  /// (`Food Manager.dc.html`'s Settings screen has no description text
  /// under any eyebrow — see `SettingsScreen.md` §1); ported verbatim from
  /// the pre-migration page's own `_section(description: ...)` helper,
  /// which predates spec 008 and adds helper copy beyond the prototype.
  /// Color (`colors.textMuted`) applied by the caller.
  static const TextStyle settingsGroupDescription = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );
}
