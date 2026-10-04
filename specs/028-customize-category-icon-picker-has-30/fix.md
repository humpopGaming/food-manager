# Bug: Customize Category icon picker has 30 icons — cap display at 12 without deleting the rest

Issue #44, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

## Problem
The Customize Category sheet's icon grid currently offers 30 emoji options. The bug ticket asks for a max of 12 — but explicitly says not to delete the extra ones, implying the full catalog should stay available in code/data while the picker itself is capped to a smaller visible/selectable set.

## Where
`src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart`:
- `_iconCatalog` (lines 85-116): 30 `_IconOption` entries across 9 groups (`fmCustomizeCategoryIconGroups`, lines 73-83).
- `_iconSection()` (lines 421-550) renders all of `_filteredIcons` (search/group-filtered subset of `_iconCatalog`) in a 6-wide `GridView`.

## Expected
Per the ticket, cap the picker at 12 icons without deleting the remaining 18 from the source data. The exact mechanism is a product/design call that needs clarifying before implementation — options include:
- Only the first 12 icons show by default, with search/group filtering still able to reveal the rest, or
- The picker is restricted to 12 "curated" icons total (a different, smaller list) while `_iconCatalog`'s full 30 remain in code for later use elsewhere (e.g. a future expanded picker).

Flagging this ambiguity explicitly rather than guessing — whoever implements this should confirm the intended behaviour with the ticket author before changing `_iconSection()`'s rendering logic.

## Repro
1. `flutter run --flavor dev` against `FoodManager_API35` emulator.
2. Open a list → `⋮` → Manage Categories → double-tap an unlocked (non-default) category row to open the Customize Category sheet.
3. Scroll the icon grid — 30 icons are selectable, not 12.

Source: Notion "Work items" board, Bugs card (in-progress) — "Max of 12 icons for customise category - dont delete the extra ones".

## Triage findings
<!-- bug-triage:findings -->
## Triage: Customize Category icon picker offers 30 icons; ticket wants max 12 without deleting the rest

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart` — `_iconCatalog` (~lines 85-116) has 30 `_IconOption`s; `_iconSection()` (~421-550) renders all of `_filteredIcons` (search/group filtered) with no cap.

### Repro
1. List `⋮` → Manage Categories → double-tap an unlocked category → Customize Category.
2. Icon grid shows/selects 30 icons, not 12.

### Suggested fix direction
Keep `_iconCatalog` intact; add a curated 12-icon subset the picker renders. Test-first: widget test that the grid shows ≤ 12 icons. A category already using a non-curated icon must still display its icon.

### Open questions for the maintainer
1. Which 12 icons are the curated set?
2. Should search / group filters still reach the other 18, or is the picker strictly limited to the 12 (other 18 kept in code only)?
3. If a category already uses one of the other 18, should it show selected in the picker or just keep rendering?
