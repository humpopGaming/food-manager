# Bug: Remove the redundant 'X' close button from all bottom sheets/drawers

Issue #46, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

## Problem
Several of the app's bottom sheets ("drawers") have a circular "X" close button in their header, in addition to the standard swipe-down-to-dismiss / tap-outside-to-dismiss gesture every `showModalBottomSheet`-based sheet already supports. The ticket asks for the X to be removed from all of them.

## Where
All `Icon(Icons.close, ...)` occurrences in sheet headers/footers:

- `src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart:308` — header close button (`Key('fm-customize-category-close')`).
- `src/FoodManager.Flutter/lib/design/lists/edit_item_sheet.dart:427` — header close button.
- `src/FoodManager.Flutter/lib/design/lists/edit_item_sheet.dart:490` — a second close icon (check context — may be a different control, e.g. clearing a field, not the sheet).
- `src/FoodManager.Flutter/lib/design/lists/edit_list_sheet.dart:312` — header close button.
- `src/FoodManager.Flutter/lib/design/lists/edit_list_sheet.dart:374` — a second close icon (check context, as above).
- `src/FoodManager.Flutter/lib/design/lists/share_list_sheet.dart:347` — header close button.

## Expected
Remove the header "X" `IconButton`/`InkWell` from each sheet listed above (verify the second occurrence in `edit_item_sheet.dart`/`edit_list_sheet.dart` isn't actually something else, e.g. a clear-field icon, before removing it). Confirm each sheet still has a working dismiss path (swipe-down, tap-outside, or an explicit Cancel/Done button in its footer) before removing its X, since for at least `customize_category_sheet.dart` the X currently sits alongside a separate Cancel button in the footer — removing the header X there is purely a dedup, but double-check sheets that *only* have the X with no other way to back out without saving.

Existing widget tests may reference these close buttons by key (e.g. `fm-customize-category-close`) — update/remove those assertions alongside the UI change, and check `*.widgetbook.dart` files for the same sheets.

## Repro
1. `flutter run --flavor dev` against `FoodManager_API35` emulator.
2. Open Customize Category, Edit Item, Edit List, or Share List sheets — each shows a circular X in its header.

Source: Notion "Work items" board, Bugs card (in-progress) — "remove the x from all draws".

## Triage findings
<!-- bug-triage:findings -->
## Triage: header "X" close button is redundant on the four bespoke bottom sheets

**Confirmed:** code-read only

### Root cause
Four sheets render a header close `InkWell` + `Icons.close` that duplicates the platform dismiss gestures:
- `src/FoodManager.Flutter/lib/design/lists/customize_category_sheet.dart:305` (`fm-customize-category-close`)
- `.../edit_item_sheet.dart:424` (`fm-edit-item-close`)
- `.../edit_list_sheet.dart:309` (`fm-edit-list-close`)
- `.../share_list_sheet.dart:344` (`fm-share-list-close`)

Dismiss paths verified: all four are presented with plain `showModalBottomSheet` (`customize_category_sheet.dart:681`, `edit_item_sheet.dart:979`, `edit_list_sheet.dart:764`, `share_list_sheet.dart:971`), so `enableDrag`/`isDismissible` default to true (swipe-down, scrim tap, system back). Customize Category and Edit Item/List also have explicit Cancel/Save/Delete actions.

The OTHER `Icons.close` hits, `edit_item_sheet.dart:490` (`fm-edit-item-name-clear`) and `edit_list_sheet.dart:374` (`fm-edit-list-name-clear`), are the text-field clear suffix buttons, not sheet closers. They must stay.

### Repro
1. Open Customize Category, Edit Item, Edit List or Share List.
2. Header shows a circular X next to the title. Expected per ticket: no X.

### Suggested fix direction
Delete the four header close buttons (and any now-empty spacing/Row slot so the title still aligns); remove/adjust the four test assertions on the `*-close` keys (they become `findsNothing`, and the tests that tap them should dismiss via the scrim or back instead). Check `*.widgetbook.dart` for references. Note `showFmBottomSheet` sheets (bottom_sheet_shell.dart) use `enableDrag:false` with a handle-only drag and have no X, so they are out of scope.

### Open questions for the maintainer
None. One note: Share List has no explicit footer button, so after the change it is dismissed only by swipe/scrim/back, which is the intent of the ticket.
