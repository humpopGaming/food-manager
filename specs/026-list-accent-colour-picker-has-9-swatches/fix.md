# Bug: List accent-colour picker has 9 swatches — cap at 6, keep blue + orange

Issue #43, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

## Problem
The Edit List sheet's "Background Color" / letter-badge colour picker (used from My Lists' per-list `⋮` menu) currently offers 9 swatches. The bug ticket asks for a max of 6, explicitly keeping a blue and an orange swatch in the set.

## Where
`src/FoodManager.Flutter/lib/design/tokens/list_swatches.dart` — `fmListSwatches` currently lists 9 entries:

1. Forest Green
2. Coral
3. Citrus Amber (orange)
4. Yellow — added 2026-10-02
5. Sky Blue (blue)
6. Lavender Berry
7. Dusty Teal
8. White — added 2026-10-02
9. Black — added 2026-10-02

These feed `edit_list_sheet.dart`'s `_swatchRow` (3 rows: badge background / letter colour / letter outline), each rendering one circle per `fmListSwatch`.

## Expected
Trim `fmListSwatches` back to 6 entries, keeping at least one blue (Sky Blue) and one orange (Coral or Citrus Amber) swatch, per the ticket. Exactly which 6 to keep is a product/design call — flagging here rather than guessing, since Yellow/White/Black were deliberately added 2026-10-02 for supermarket-brand-matching letter badges (see file header comment and recent commits `4c8e922`, `eb77c5f`, `d1e183e`). Whoever picks this up should confirm with the ticket author which 3 to drop before trimming the list.

Note: `ShoppingList.color`/`currentTextColor`/`currentOutlineColor` persist a swatch's `id` (a slug of its label) — removing a swatch that's currently in use by an existing list will make `fmListSwatchById` return null for that list, falling back to the default swatch (`fmListSwatches.first`). Confirm this fallback behaviour is acceptable, or add a migration note.

## Repro
1. `flutter run --flavor dev` against `FoodManager_API35` emulator.
2. Open My Lists → any list's `⋮` menu → Edit List (or long-press/edit affordance that opens `edit_list_sheet.dart`).
3. Count the colour swatches in the badge-colour row: 9, not 6.

Source: Notion "Work items" board, Bugs card (in-progress) — "Max of six colour only (ensuring that blue and orange are maintained) for the my lists detail draw".

## Triage findings
<!-- bug-triage:findings -->
## Triage: Edit List colour picker offers 9 swatches; ticket wants max 6 (keep blue + orange)

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/design/tokens/list_swatches.dart` — `fmListSwatches` has 9 entries (Forest Green, Coral, Citrus Amber, Yellow, Sky Blue, Lavender Berry, Dusty Teal, White, Black). `edit_list_sheet.dart`'s `_swatchRow` renders one circle per entry, three rows.

### Repro
1. Lists Home → a list's `⋮` → Edit List.
2. Count swatches: 9, not 6.

### Suggested fix direction
Trim `fmListSwatches` to 6 (test-first: assert length ≤ 6 and that Sky Blue + an orange remain). Removed ids fall back via `fmListSwatchById` → null → `fmDefaultListSwatch`, so lists using a removed colour silently revert to Forest Green unless the fallback/migration is handled.

### Open questions for the maintainer
1. Which 3 of the 9 to drop? Proposed keep: **Forest Green, Citrus Amber (orange), Sky Blue (blue), Yellow, White, Black**? — or drop Yellow/White/Black (added 2026-10-02 for supermarket-brand badges) and keep the original 6 minus one? Needs your call.
2. Is silent fallback to the default for lists already using a dropped colour acceptable, or should the removed swatch stay renderable for existing lists (hidden from the picker only)?
