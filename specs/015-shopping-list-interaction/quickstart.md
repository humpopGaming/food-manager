# Quickstart: Shopping-List Interaction Fixes

## Prerequisites

- `src/FoodManager.Flutter` set up (`flutter pub get` already run).
- `FoodManager_API35` Android emulator available for the categorisation-pipeline
  `integration_test/` suites (required by CLAUDE.md's definition-of-done since US2 adds a
  new `CorrectionService.record` call site).

## Manual verification per user story

### US1 — Category reorder reflects on the list

1. `flutter run` on the emulator/device.
2. Create (or use) a list with categories A, B, C (in that order) each holding ≥ 1 item.
3. Open the shopping list → overflow menu → **Manage categories**.
4. Drag category **A** to the bottom → order becomes B, C, A.
5. Go back to the shopping list.
6. **Expected**: sections now render in order B, C, A — no restart needed.

### US2 — Recategorise via the edit sheet

1. Add an item (it lands in some category, possibly "Uncategorised").
2. Double-tap the item to open the edit sheet.
3. **Expected**: the top row shows `[category ▾] [item name]`.
4. Open the dropdown → pick a category that currently has **no items** on this list.
5. Press Done.
6. **Expected**: the item now appears under that category's section (newly shown), and a
   correction was recorded — verify by adding a similarly-named new item later and
   confirming it's suggested into the same category.

### US3 — Quantity on add

1. On the shopping list, tap the name field and type an item name (don't submit yet).
2. **Expected**: the quantity field/steppers and the add button animate from disabled/faded
   to enabled over ~150ms.
3. Tap **+** twice → quantity shows 3.
4. Tap **−** repeatedly past 1 → stops at 1, never goes lower or to 0.
5. Submit.
6. **Expected**: the new row shows the item with "×3" (or the row's quantity display) and
   the add bar resets to quantity 1 with the keyboard still up and focus back on the name
   field.
7. Add a second item without touching the quantity control at all.
8. **Expected**: it shows quantity 1 on the row (always shown, per FR-009).
9. With the keyboard open, confirm the add bar is not hidden behind it.

## Automated verification

```powershell
cd src/FoodManager.Flutter
flutter test                                    # all unit/widget tests
flutter test test/pages/shopping_list_page_test.dart
flutter test test/design/lists/edit_item_sheet_test.dart
flutter test test/design/lists/add_item_bar_test.dart
```

Then, per CLAUDE.md definition-of-done (categorisation pipeline touched by US2):

```powershell
./deploy/run.ps1   # boots FoodManager_API35 if needed, builds/installs/launches
# run the categorisation accuracy/parity/latency integration_test/ suites on-device
```

If the emulator suites cannot be run in the current environment, this work MUST NOT be
called PR-ready — state exactly which suites were skipped and why, per CLAUDE.md.
