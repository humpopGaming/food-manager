# Bug: Customize Category colour picker has 20 swatches — cap at 6

Issue #45, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

## Problem
The Customize Category sheet's "Background Color" swatch grid currently offers 20 options. The bug ticket asks for a max of 6.

## Where
`src/FoodManager.Flutter/lib/design/tokens/category_swatches.dart` — `fmCategorySwatches` lists 20 `FmCategorySwatch` entries (Botanical Green, Sage Green, Fresh Mint, Warm Terracotta, Amber Gold, Dijon Mustard, Crisp Peach, Vintage Rose, Coral Blossom, French Lavender, Soft Violet, Sky Blue, Ocean Mist, Teal Waters, Warm Olive, Chocolate Clay, Warm Stone, Soft Charcoal, Spiced Plum, Sunny Lemon).

Consumed by `customize_category_sheet.dart`'s `_colorSection()` (lines 372-419), which renders all of `fmCategorySwatches` in a 2-row horizontal `GridView`.

## Expected
Trim `fmCategorySwatches` to 6 entries. Which 6 to keep is a product/design call not specified in the ticket — needs confirmation with the ticket author before implementation (unlike the list-swatch bug, no specific colours were called out here to preserve).

Note: `Category.color` persists a swatch's `id`; removing a swatch currently in use by an existing category will make `fmCategorySwatchById` return null for that category, falling back to `fmDefaultCategorySwatch` (Botanical Green) per `category_management_page.dart`'s `_categoryColor` getter (line ~296). Confirm this fallback is acceptable.

## Repro
1. `flutter run --flavor dev` against `FoodManager_API35` emulator.
2. Open a list → `⋮` → Manage Categories → double-tap an unlocked (non-default) category row to open the Customize Category sheet.
3. Count the colour swatches: 20, not 6.

Source: Notion "Work items" board, Bugs card (in-progress) — "Max of 6 colours for customise category".

## Triage findings
<!-- bug-triage:findings -->
## Triage: Customize Category colour picker offers 20 swatches; ticket wants max 6

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/design/tokens/category_swatches.dart` — `fmCategorySwatches` has 20 entries; `customize_category_sheet.dart`'s `_colorSection()` (~372-419) renders them all.

### Repro
1. List `⋮` → Manage Categories → double-tap an unlocked category → Customize Category.
2. Count colour swatches: 20, not 6.

### Suggested fix direction
Trim `fmCategorySwatches` to 6 (test-first: assert length ≤ 6). Categories storing a removed swatch id fall back to `fmDefaultCategorySwatch` (Botanical Green) via `category_management_page.dart`'s `_categoryColor`.

### Open questions for the maintainer
1. Which 6 colours? Not specified in the ticket. Suggest a spread such as Botanical Green, Warm Terracotta, Amber Gold, Vintage Rose, Sky Blue, French Lavender.
2. Is silent fallback to Botanical Green for categories using a removed colour acceptable, or should removed swatches stay renderable (hidden from the picker only)? (Note #43 asks the same question for lists — suggest one consistent answer.)
