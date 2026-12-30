// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), read 2026-08-09.
//
// `tokens/spacing.css` only names the row-padding/gap/checkbox-size steps
// as CSS custom properties. The per-density name/qty/note/grip/checkIcon
// sizes below have no CSS var at all — they only exist as the `ITEM_SIZES`
// JS object inside `Food Manager.dc.html` itself (the higher-ranked
// source, ground truth for every value per the spec's conflict rule).
// `components/lists/ItemRow.jsx`'s own `SIZES` map is an approximation of
// this (e.g. checkIcon derived as `box - 6`) that doesn't match the real
// app's numbers — the values below are copied from `Food Manager.dc.html`,
// not the approximated component file.
library;

/// The app's single density lever (Settings > List item size), smallest first.
/// `small` ("Compact") is the default. The two below it (issue #171) save space
/// with padding and gaps only as far as the 48dp touch target allows.
enum FmDensity { tiny, extraSmall, small, medium, large }

/// Per-density measurements for `ItemRow`, from `Food Manager.dc.html`'s
/// `ITEM_SIZES` map.
class FmItemRowDensityValues {
  const FmItemRowDensityValues({
    required this.rowPadY,
    required this.gap,
    required this.checkboxSize,
    required this.checkIconSize,
    required this.gripSize,
    required this.nameSize,
    required this.qtySize,
    required this.noteSize,
    required this.catNameSize,
    required this.rowGap,
    required this.sectionGap,
  });

  final double rowPadY;
  final double gap;
  final double checkboxSize;
  final double checkIconSize;
  final double gripSize;
  final double nameSize;
  final double qtySize;
  final double noteSize;

  /// `ITEM_SIZES[..].catName` — the Categories-management screen's row
  /// name size (12/12.5/13), from the *same* `ITEM_SIZES` map as every
  /// other field here, just a column `ItemRow` itself doesn't read. See
  /// `specs/008-design-system-component-library/extractions/
  /// CategoriesPage.md` §1.
  final double catNameSize;

  /// Space under an item card.
  final double rowGap;

  /// Space above a category header.
  final double sectionGap;
}

class FmSpacing {
  const FmSpacing._();

  /// `${pad}px 16px ${pad}px 13px` in `ItemRow.jsx` — the horizontal
  /// padding is fixed, only vertical padding is density-driven.
  static const double rowPadXLeft = 13;
  static const double rowPadXRight = 16;

  /// `gripStyle.paddingLeft` in `Food Manager.dc.html` — extra inset
  /// before the drag grip, on top of the row's density gap.
  static const double gripLeadingInset = 2;

  static const Map<FmDensity, FmItemRowDensityValues> itemRow = {
    FmDensity.tiny: FmItemRowDensityValues(
      rowPadY: 0,
      gap: 6,
      checkboxSize: 16,
      checkIconSize: 12,
      gripSize: 13,
      nameSize: 12,
      qtySize: 10,
      noteSize: 11,
      catNameSize: 11,
      rowGap: 2,
      sectionGap: 10,
    ),
    FmDensity.extraSmall: FmItemRowDensityValues(
      rowPadY: 3,
      gap: 8,
      checkboxSize: 18,
      checkIconSize: 14,
      gripSize: 14,
      nameSize: 13,
      qtySize: 10.5,
      noteSize: 11.5,
      catNameSize: 11.5,
      rowGap: 4,
      sectionGap: 14,
    ),
    FmDensity.small: FmItemRowDensityValues(
      rowPadY: 8,
      gap: 10,
      checkboxSize: 20,
      checkIconSize: 15,
      gripSize: 15,
      nameSize: 14,
      qtySize: 11,
      noteSize: 12,
      catNameSize: 12,
      rowGap: 8,
      sectionGap: 20,
    ),
    // Real Stitch markup (`shopping-list.html`'s `check-box` button): a
    // fixed `w-6 h-6` (24px) box with an 18px checkmark glyph inside
    // (`text-[18px]`, a 0.75 icon/box ratio) — this density's checkbox was
    // still the old pre-Stitch `21px`/`12px` (found 2026-09-17 design QA,
    // visibly smaller than Stitch side by side), bumped to match exactly
    // since `medium` was the app's default at the time. `small`/`large` are scaled by
    // the same 0.75 ratio around this corrected baseline to keep the
    // density ladder's relative step.
    FmDensity.medium: FmItemRowDensityValues(
      rowPadY: 11,
      gap: 12,
      checkboxSize: 24,
      checkIconSize: 18,
      gripSize: 16,
      nameSize: 15,
      qtySize: 11.5,
      noteSize: 12.5,
      catNameSize: 12.5,
      rowGap: 8,
      sectionGap: 20,
    ),
    FmDensity.large: FmItemRowDensityValues(
      rowPadY: 15,
      gap: 14,
      checkboxSize: 28,
      checkIconSize: 21,
      gripSize: 18,
      nameSize: 16,
      qtySize: 12,
      noteSize: 13,
      catNameSize: 13,
      rowGap: 8,
      sectionGap: 20,
    ),
  };

  /// Android translation (spec Edge Cases): the app's own web touch target
  /// is a 10px padding + negative margin trick around the checkbox
  /// (effectively box+20px — still under 48dp at every density). Android's
  /// accessibility minimum is 48dp regardless, so the checkbox keeps its
  /// visual size but gains a hit area of at least this value instead.
  static const double tapTargetMinAndroid = 48;

  /// Real Stitch markup (STITCH-HANDOVER.md, `shopping-list.html`): the
  /// category header itself (`div.flex.items-center.justify-between.px-1`)
  /// carries NO vertical padding at all — only `px-1` (4px horizontal,
  /// folded into the existing 16px `categoryHeaderPadX` below rather than
  /// added on top). The vertical rhythm around it is entirely the
  /// category-group's own `gap-2` (8px, header→first item) and the
  /// `grocery-items-container`'s `gap-5` (20px, between category
  /// sections — ported as the `Padding(top: 20)` the caller already wraps
  /// this header in, `shopping_list_page.dart`'s `_buildRowWidget`). The
  /// old `13px 16px 11px` values below were this widget's OWN top/bottom
  /// padding stacked ON TOP of that 20px wrapper — a double-padding bug
  /// (found 2026-09-17 design QA) that pushed each category ~33px from the
  /// item above it instead of Stitch's 20px.
  static const double categoryHeaderPadTop = 0;
  static const double categoryHeaderPadX = 16;
  static const double categoryHeaderPadBottom = 8;

  /// `<!-- TOP NAV -->` block in `Food Manager.dc.html` (no `.prompt.md`
  /// backs this element either — see `nav/top_nav_bar.dart`'s header
  /// comment). Outer row padding `10px 10px 10px 6px` (T/R/B/L).
  static const double topNavPadTop = 10;
  static const double topNavPadRight = 10;
  static const double topNavPadBottom = 10;
  static const double topNavPadLeft = 6;

  /// Gap between the nav row's children (`gap:6px`).
  static const double topNavGap = 6;

  /// Per-button visual footprints (not full 48dp touch targets — see the
  /// component file header for why the tap-target mandate is only
  /// partially applied here).
  static const double topNavBackButtonWidth = 40;
  static const double topNavBackButtonHeight = 40;
  static const double topNavCollabButtonWidth = 38;
  static const double topNavShareButtonWidth = 38;
  static const double topNavIconButtonHeight = 40;
  static const double topNavOverflowButtonWidth = 36;

  /// Icon (not button footprint) sizes, from each `<svg width=".." height="..">`.
  static const double topNavBackIconSize = 24;
  static const double topNavCollabIconSize = 20;
  static const double topNavShareIconSize = 21;
  static const double topNavOverflowIconSize = 20;

  /// `navTitlePad`: `'0px'` when the back button shows, `'10px'` otherwise.
  static const double topNavTitlePadWithBack = 0;
  static const double topNavTitlePadNoBack = 10;

  /// Overflow menu popover geometry (`min-width:200px`, `border-radius:10px`).
  static const double topNavMenuMinWidth = 200;
  static const double topNavMenuRadius = 10;

  /// Lists Home row (`fgStyle.padding` `'16px'` all sides, `gap:'12px'`),
  /// from `Food Manager.dc.html`'s `listsView` builder. No `.prompt.md`
  /// backs this element either — see `lists/list_row.dart`'s header
  /// comment, and the extraction spec at
  /// `specs/008-design-system-component-library/extractions/ListsHome.md`.
  static const double listRowPad = 16;
  static const double listRowGap = 12;

  /// Owner/shared badge circle (`ownerBadgeStyle`/`sharedBadgeStyle`
  /// `width`/`height: '30px'`) and its inner icon (`width="16" height="16"`
  /// on the badge SVGs).
  static const double listRowBadgeSize = 30;
  static const double listRowBadgeIconSize = 16;

  /// `FmAddListBar`'s field/button geometry, from `Food Manager.dc.html`'s
  /// "ADD LIST BAR" block: outer bar padding `'10px 12px 12px'` (T/R+L/B),
  /// field/button height `52px`, field radius `10px` (the prototype's own
  /// literal — spec.md's token-value summary says "6-8px for inputs", but
  /// the prototype, the higher-ranked source, uses `10px` here, same as
  /// `TopNavBar`'s overflow-menu radius), inter-field gap `10px`, floating
  /// label inset `top:8px;left:12px`, input text inset `26px 12px 10px
  /// 12px` (T R B L, the 26px top clears the floating label).
  static const double addBarPadTop = 10;
  static const double addBarPadX = 12;
  static const double addBarPadBottom = 12;
  static const double addBarFieldHeight = 52;
  static const double addBarFieldRadius = 10;
  static const double addBarGap = 10;
  static const double addBarLabelTop = 8;
  static const double addBarLabelLeft = 12;
  static const double addBarInputPadTop = 26;
  static const double addBarInputPadX = 12;
  static const double addBarInputPadBottom = 10;

  /// `FmListsHomeEmptyState`'s block padding (`'60px 32px 40px'`, T/X/B)
  /// and title-to-subtitle gap (title's `margin-bottom:8px`), from
  /// `Food Manager.dc.html`'s Lists Home `noLists` block — distinct from,
  /// and not to be confused with, the *shopping-list* screen's separate
  /// `isEmpty` block ("Nothing to grab.") which has different copy/sizes.
  static const double listsHomeEmptyPadTop = 60;
  static const double listsHomeEmptyPadX = 32;
  static const double listsHomeEmptyPadBottom = 40;
  static const double listsHomeEmptyGap = 8;

  /// `FmCategoryRow`'s swipe-to-delete geometry, from `catMove`/`catUp`
  /// (`Food Manager.dc.html` lines ~1337-1386): one-directional (left
  /// only, `catMove` forces `sx = 0` for any positive `dx` — categories
  /// have no "checked" state to swipe right into, unlike `ItemRow`'s
  /// bidirectional swipe), clamped to `[-swipeMaxDx, 0]`, committing past
  /// `swipeDeleteThreshold`, animating out to `swipeExitDx` on commit. See
  /// `specs/008-design-system-component-library/extractions/
  /// CategoriesPage.md` §3/§6. Same shape/values as `ItemRow`'s
  /// still-unimplemented swipe (`ItemRow.md` §3) — kept as separate
  /// constants rather than shared, since `ItemRow`'s swipe doesn't exist
  /// yet to depend on these.
  static const double categorySwipeMaxDx = 170;
  static const double categorySwipeDeleteThreshold = 95;
  static const double categorySwipeExitDx = 400;

  /// Shopping-list progress bar track height (`<!-- PROGRESS -->` block,
  /// `height:3px`). See `specs/008-design-system-component-library/
  /// extractions/ShoppingListScreen.md` §1.
  static const double progressBarHeight = 3;

  /// The shopping-list screen's own empty state ("Nothing to grab.") —
  /// `padding:'0 32px 80px'`, distinct from `listsHomeEmpty*` above (see
  /// that field's own comment).
  static const double shoppingEmptyPadX = 32;
  static const double shoppingEmptyPadBottom = 80;

  /// The "Everything's grabbed." all-done notice — `padding:'28px 16px
  /// 20px'` (T/X/B), shown once every category's items are checked but at
  /// least one checked item still exists (`allDone: total > 0 &&
  /// activeCount === 0`).
  static const double allDoneNoticePadTop = 28;
  static const double allDoneNoticePadX = 16;
  static const double allDoneNoticePadBottom = 20;

  /// Checked-items section toggle row — `padding:16px`, `gap:8px` between
  /// the label and chevron.
  static const double checkedSectionPad = 16;
  static const double checkedSectionGap = 8;

  /// Auto-delete notice under the expanded checked section —
  /// `padding:'10px 16px 12px'` (T/X/B).
  static const double checkedNoticePadTop = 10;
  static const double checkedNoticePadX = 16;
  static const double checkedNoticePadBottom = 12;

  /// Add-item bar, from `Food Manager.dc.html`'s "ADD BAR" block: outer
  /// padding `'10px 13px'`, fixed `height:72px`, `gap:10px`; name field
  /// `flex:1` at the shared `addBarFieldHeight` (52px, `borderRadius:10px`,
  /// SAME token as `FmAddListBar`'s field); quantity field fixed
  /// `width:96px` at the same height, its mini inc/dec column `width:30px`;
  /// submit button `52x52`, `borderRadius:10px` — NOT the pill/circle shape
  /// the pre-migration page used (`BorderRadius.circular(9999)`), a
  /// fidelity gap corrected here. See `ShoppingListScreen.md` §1.
  static const double addItemBarPadTop = 10;
  static const double addItemBarPadX = 13;
  static const double addItemBarHeight = 72;
  static const double addItemBarQtyFieldWidth = 96;
  static const double addItemBarQtyStepColWidth = 30;
  static const double addItemBarButtonRadius = 10;

  /// `FmEditItemSheet`, from `Food Manager.dc.html`'s `<!-- EDIT ITEM SHEET
  /// -->` block and its `editContentWrapStyle`/`editInputFieldStyle`/
  /// `fieldBoxStyle`/`stepBtnStyle`/`chipStyle`/`moreOptionsRowStyle`/
  /// `noteFieldWrapStyle` style objects. See `specs/008-design-system-
  /// component-library/extractions/EditItemSheet.md` §1.
  static const double editItemContentPadX = 20;
  static const double editItemContentPadBottom = 24;
  static const double editItemContentGap = 12;
  static const double editItemFieldHeight = 46;
  static const double editItemFieldRadius = 6;
  static const double editItemFieldPadX = 14;
  static const double editItemFieldBoxPadTop = 5;
  static const double editItemFieldBoxPadX = 12;
  static const double editItemStepperSize = 46;
  static const double editItemStepperRadius = 14;
  static const double editItemRowGap = 10;
  static const double editItemChipGap = 6;
  static const double editItemMoreOptionsPadY = 4;
  static const double editItemMoreOptionsPadX = 2;
  static const double editItemNoteFieldMaxHeight = 52;
  static const int editItemNameMaxLength = 40;

  /// `FmChip`, from `components/core/Chip.jsx` (mirrored) — `height:24px`,
  /// `padding:'0 11px'`, `border-radius: var(--fm-radius-pill)`.
  static const double chipHeight = 24;
  static const double chipPadX = 11;

  /// `FmToast`/`FmToastHost`, from `Food Manager.dc.html`'s `<!-- TOAST -->`
  /// block (lines 314-328). See `specs/008-design-system-component-library/
  /// extractions/ToastNotifications.md` §1. The slot padding (`0 12px 8px`)
  /// belongs to the toast's *host* (its position within the page column),
  /// not the toast card itself — kept as separate constants from the card's
  /// own internal row padding.
  static const double toastSlotPadX = 12;
  static const double toastSlotPadBottom = 8;
  static const double toastPadX = 16;
  static const double toastPadY = 13;
  static const double toastIconTextGap = 10;
  static const double toastActionGap = 10;

  /// `18x18` (`undo` kind) vs `16x16` (`info`/`added`) inline SVG icon size.
  static const double toastIconSizeUndo = 18;
  static const double toastIconSizeOther = 16;

  /// Countdown-bar track/fill height (`undo` kind only), `height:3px`. Kept
  /// as its own constant rather than reusing `progressBarHeight` — same
  /// value, different semantic source, per this project's established
  /// convention (see `FmMotion.categorySwipe`'s own comment for precedent).
  static const double toastBarHeight = 3;

  /// `FmSettingsRow`/`FmSettingsGroup`, from `Food Manager.dc.html`'s
  /// Settings screen block (`showSettings`, lines ~77-118) and
  /// `components/settings/SettingsRow.jsx` (`padding: '16px 16px'`). See
  /// `specs/008-design-system-component-library/extractions/
  /// SettingsScreen.md` §1. Row padding is uniform on all four sides (unlike
  /// `ItemRow`'s split X/Y padding) — the prototype's own settings rows use
  /// a single `16px 16px` value, not the picker-sheet rows' `15px 16px`
  /// (that sheet is a separate, not-yet-built inventory item, out of scope
  /// here).
  static const double settingsRowPad = 16;

  /// Gap between a row's trailing muted label (`selectedDeleteLabel`/
  /// `selectedSizeLabel`) and its chevron (`gap:8px` on the trailing
  /// `<div>`).
  static const double settingsRowTrailingGap = 8;

  /// Chevron icon size (`<svg width="18" height="18">`) on navigational
  /// rows ("Accept shared list", "Delete after", "Row size").
  static const double settingsChevronSize = 18;

  /// Checkmark icon size (`<svg width="20" height="20">`,
  /// `components/settings/SettingsRow.jsx`) on a selected picker-option row.
  static const double settingsCheckmarkSize = 20;

  /// Settings screen outer scroll padding (`padding:'20px 16px 28px'`, T/X/B
  /// — same value as the pre-migration page's own `_settingsList()`).
  static const double settingsScreenPadTop = 20;
  static const double settingsScreenPadX = 16;
  static const double settingsScreenPadBottom = 28;

  /// Gap between one `FmSettingsGroup` and the next (`margin-bottom:28px` on
  /// every settings card block in the prototype).
  static const double settingsGroupGap = 28;

  /// Gap between a group's eyebrow label (and optional description) and its
  /// card (`margin:'0 0 12px 2px'` on the eyebrow `<div>`).
  static const double settingsEyebrowGap = 12;
}
