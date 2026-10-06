# Bug: Remove dead hairline-edge branch in FmListBadge (luminance > 0.85) now White background is gone

Issue #62, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

After #43 capped the background picker at 6 swatches, no background exceeds luminance 0.85 (Yellow ~0.84), so the border branch in list_badge.dart (~line 96) and fmListBadgeEdge are unreachable and untested. Remove them, or add a reaching test. Found by Feature Factory final review of #43.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Dead hairline-edge branch in FmListBadge (luminance > 0.85) now that the White background is gone

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/design/lists/list_badge.dart:96` — `border: background.computeLuminance() > 0.85 ? Border.all(color: fmListBadgeEdge) : null` can never be true. `background` comes only from `fmListSwatchById(color) ?? fmDefaultListSwatch` (line 72), i.e. one of the 6 `fmListSwatches` (`lib/design/tokens/list_swatches.dart`). The lightest is Yellow `#FFF000`, relative luminance ≈ 0.835. White/Black exist only in `fmListAccentSwatches` (Letters/Outline rows) and `fmListSwatchById` deliberately returns null for them. `fmListBadgeEdge` (line 19) is used nowhere else, and no test in `test/` references it or the border (`list_badge_test.dart` only covers letters/outline and the white-background→default fallback).

### Repro
1. Read `FmListBadge.build` and `fmListSwatches`: compute luminance for each of the 6 swatches (max ≈ 0.835, Yellow).
2. Observed: the `> 0.85` branch is unreachable, untested. Expected: no unreachable code.

### Suggested fix direction
Remove the `border:` argument, the `fmListBadgeEdge` constant and its doc comment/comment at line 95. Do NOT touch the similar `luminance > 0.85` check in `lib/design/lists/edit_list_sheet.dart:464` — that one renders the accent rows, which include White, so it is reachable. Note the margin is thin (0.835 vs 0.85), so a comment next to the removal, or a small test asserting every `fmListSwatches` colour has luminance ≤ 0.85, would stop a future lighter swatch silently vanishing on a white card. The issue's alternative (add a reaching test) is not possible without adding a swatch.

### Open questions for the maintainer
None — clear-cut. (Optional: whether to add the luminance guard test; I'd suggest yes.)

---

# Bug: Customize Category colour section: tidy layout for 6 swatches + document removed-colour fallback on Category.color

Issue #64, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

Follow-ups from #45 (cap to 6 swatches), found by Feature Factory final review:
1. `_colorSection` in customize_category_sheet.dart is still a horizontally-scrolling 2-row GridView in a fixed 92px box, built for 20 swatches; with 6 it should be a simple non-scrolling Row/Wrap.
2. The `Category.color` doc comment (lib/models/category.dart) should mention that a saved id no longer offered renders as the default swatch, and that opening+saving the sheet rewrites it to the default.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Customize Category colour section still laid out for 20 swatches; Category.color doc omits removed-colour fallback

**Confirmed:** code-read only

### Root cause
Two parts, both as the ticket describes:

1. `src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart:371-411` (`_colorSection`) — a `SizedBox(height: 92)` wrapping a horizontally-scrolling `GridView.builder` with `crossAxisCount: 2`, built for 20 swatches. `fmCategorySwatches` now has 6 (`lib/design/tokens/category_swatches.dart:48`), so it renders as 2 rows × 3 columns of 40px tiles in a scroll view that has nothing to scroll, with a fixed height. The grid's key `fm-customize-category-swatch-grid` is not referenced by any test (the per-swatch keys `fm-customize-category-swatch-<id>` are the ones that matter and must be kept).
2. `lib/models/category.dart` — the `Category.color` doc says only "null falls back to display-only decorative defaults". It doesn't say a saved id no longer offered resolves to the default swatch via `fmCategorySwatchOrDefault`, nor that the sheet seeds `_selectedSwatchId` from that (`customize_category_sheet.dart:174`) and `_save()` (line ~205) writes it back, so opening + saving silently rewrites a removed colour to `fmDefaultCategorySwatch` (Botanical Green).

### Repro
1. Open the Customize Category sheet; the BACKGROUND COLOR block is a fixed 92px non-scrolling horizontal grid.
2. Save a category with a colour id not in the 6 (e.g. a pre-#45 swatch): the sheet shows the default selected; Save persists the default.

### Suggested fix direction
Replace the `GridView` with a non-scrolling `Wrap` (spacing/runSpacing 10, 40×40 tiles, same `GestureDetector`/key/haptic/selected border) and drop the fixed 92px height. Extend the `Category.color` doc comment with the fallback + rewrite-on-save behaviour. Keep tile keys unchanged so existing sheet tests still pass; a widget test can assert all 6 swatches are visible without scrolling.

### Open questions for the maintainer
None. (Whether rewriting the removed colour on save is *desired* is out of scope — the ticket asks only to document it.)

---

# Bug: Customize Category icon picker: show a saved non-picker icon as selected/indicated

Issue #66, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

Follow-up from #44 (icon picker capped to 12). A category saved with an icon outside the 12 picker icons keeps it, but when the sheet opens no tile shows as selected, so there's no sign of the current icon or that Save keeps it. Consider showing the current icon (e.g. a 'Current' tile or preview). Found by Feature Factory review of #44.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Customize Category icon picker shows no selection when the saved icon isn't one of the 12 picker icons

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart`:
- Line 173 `_selectedIcon = widget.currentIcon ?? _iconCatalog.first.emoji` correctly keeps an out-of-picker icon (e.g. 🍫, `_iconCatalog[~28]`) as the selection, and `_save()` (line ~205) saves it.
- But the icon grid (lines ~505-540) renders only `_filteredIcons`, drawn from `_pickerIcons` (first `fmCustomizeCategoryPickerIconCount` = 12). The highlight is `option.emoji == _selectedIcon`, which is false for every tile when the saved icon is outside the 12 — so nothing appears selected and the user has no sign of the current icon, nor that Save keeps it. (Existing tests at `test/design/lists/customize_category_sheet_test.dart:222,235` cover the keep-on-save behaviour but not any visible indication.)

### Repro
1. Have a category whose saved `icon` is outside the first 12 (e.g. 🍫 or ☕).
2. Open its Customize Category sheet and view the ICON section.
3. Observed: 12 tiles, none highlighted. Expected: the current icon is visible/indicated.

### Suggested fix direction
When `_selectedIcon` isn't among `_pickerIcons`, show it as an extra, selected-styled tile (e.g. a leading "Current" tile above/inside the grid, using the existing selected border style) that stays visible regardless of search/group filter; tapping another icon replaces the selection and the tile may disappear. Keep the 12-icon cap and the dormant catalog as-is (issue #44 decision). Needs a widget test: open with `currentIcon: '🍫'`, expect a selected current-icon tile; pick another icon, expect it deselected.

### Open questions for the maintainer
Product choice on presentation: a "Current" tile in the grid (grid is a fixed 208px, 6 columns × 2 rows = exactly 12 so a 13th tile would scroll) vs a separate preview row above the grid. I'd recommend the separate row (e.g. "Current: 🍫") to avoid scrolling the grid; please confirm or pick otherwise before approving. Also note the sheet's default for a category with a null icon is `_iconCatalog.first` (🥫), which *is* in the picker, so that case is unaffected.
