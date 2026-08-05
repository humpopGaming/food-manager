# Quickstart: Validating Multi List Functionality End-to-End

Manual validation using the `FoodManager_API35` emulator (single device for Stories 1-6) plus a second device/emulator for the sharing-specific stories (7-9), against a locally-run `FoodManager.Api`, following this repo's existing `run.ps1`/`deploy-flutter.ps1` workflow. Where a story depends on 005-list-sharing's existing mechanics (invite generation/redemption, offline outbox, real-time item sync), assume those already work as verified by `specs/005-list-sharing/quickstart.md` — this file only re-verifies the *new* list-level behavior layered on top.

## Setup

1. Start `FoodManager.Api` locally (`dotnet run` from `src/FoodManager.Api`).
2. Boot the `FoodManager_API35` emulator via `./deploy/run.ps1`, or `./deploy/deploy-flutter.ps1` if it's already running.
3. For Stories 7-9, boot a second emulator/device with its own separate install.

## Story: Fresh install default list (FR-023, SC-009)

1. Uninstall/clear data for the app, then launch it for the very first time (no pre-existing `shopping-list.json`, no `lists.json`).
2. **Expect**: Lists Home shows exactly one list, named "My List", with zero items — no setup screen, no empty Lists Home.

## Story: Upgrade migration (FR-009, SC-004)

1. From a build predating this feature (or a manually seeded legacy `shopping-list.json` with several items), upgrade/install this feature's build over it.
2. **Expect**: Lists Home shows exactly one list, named "Shopping List", containing every item that existed before the upgrade, unmodified (SC-004) — no data loss, no duplicate items.

## User Story 1 — Create and switch between multiple lists (P1)

1. On Lists Home, tap the "Add a list" field, type a name (e.g. "Hardware Store"), confirm.
2. **Expect**: the new list appears on Lists Home within 15s (SC-001), empty, and Lists Home remains the current screen (Acceptance Scenario 1).
3. Single-tap the new list. **Expect**: it opens, showing zero items; add an item here.
4. Tap back, single-tap the original list. **Expect**: only its own items are shown — the item just added to "Hardware Store" does not appear (SC-003), and switching feels instant (SC-002, under 1s).
5. On Lists Home, press and hold a list row until it visibly lifts (a short delay, matching the existing item/category long-press-then-drag feel), then drag it above/below another row. **Expect**: the two rows swap order and the change persists after restarting the app.
6. On Lists Home, swipe a list row left, then right. **Expect**: the row moves slightly, then always snaps back with a small shake — nothing is deleted or completed by this gesture, regardless of direction or how far within the bound you swipe (Acceptance Scenario 6).

## User Story 2 — Rename a list (P2)

1. Double-tap a list on Lists Home. **Expect**: a bottom sheet opens with an editable name field pre-filled with the current name.
2. Clear the field entirely and tap "Done". **Expect**: the rename is rejected and the list keeps its previous name (Acceptance Scenario 2).
3. Change the name to something new and tap "Done". **Expect**: the new name appears immediately on Lists Home and in the list's own top-nav title when opened.

## User Story 3 — Delete a list (P3)

1. With two or more lists, double-tap one, choose "Delete list". **Expect**: a confirmation dialog appears before anything is removed (Acceptance Scenario 1).
2. Confirm. **Expect**: the list and its items are gone, a brief undo toast appears, and tapping "Undo" restores the list with all its items intact.
3. Repeat without tapping undo; **expect** the list stays deleted after the toast expires.
4. Delete lists down to the very last one, then delete that one too. **Expect**: this is now allowed (no blocking dialog) — Lists Home shows an empty-state message inviting the user to add a new list, and the "Add a list" control is still present and usable (FR-007, Acceptance Scenario 3).

## User Story 4 — Duplicate a list (P4)

1. Create a list with a mix of purchased and unpurchased items.
2. Double-tap it, choose "Duplicate list", then "Whole list". **Expect**: a new list named "<original> copy" appears with identical items and category order (Acceptance Scenario 1).
3. Edit an item on the original. **Expect**: the duplicate is unaffected, and vice versa (Acceptance Scenario 3).
4. Repeat duplication choosing "Unpurchased items" only. **Expect**: the new list contains only items that weren't purchased on the source (Acceptance Scenario 2). Repeat again choosing "Purchased items" and "Empty" and confirm each matches its description.

## Story: Manage Categories is global, ordering is per-list (FR-011, FR-012, FR-017, SC-006)

1. Open list A's "Manage categories" (context menu), reorder two categories.
2. Open list B's "Manage categories", set a different order for the same categories.
3. Restart the app. **Expect**: list A and list B each still show their own independently set order (SC-006).
4. From list A's Manage Categories, delete a category that has items assigned on *both* list A and list B.
5. **Expect**: the category disappears from *both* lists' Manage Categories screens, and its items on both lists reassign to "Uncategorized" — not just on list A (Edge Case, FR-017).

## User Story: Navigation shell replaces the 3-tab bar (FR-014, SC-007)

1. From a freshly opened app, confirm there is no bottom tab bar anywhere — Lists Home is the first screen.
2. From Lists Home, reach Settings via the context menu (⋮ top right). **Expect**: reachable in at most 2 taps (SC-007).
3. Open a list, reach Settings via its context menu. **Expect**: also reachable, same place in the menu.
4. From a list's Manage Categories screen, reach Settings via its context menu. **Expect**: still reachable (only "Settings" is offered there, per FR-016).

## Story: Per-list sharing and ownership (FR-013, FR-020, requires a second device)

1. On Device A, create a second list ("List X") alongside its default list, and share only "List X" (via its context menu → Settings, or the double-tap actions sheet's "Share list").
2. **Expect**: Device A's *other* list remains local-only and unaffected — verify no network calls are made for it (FR-013, matching 005's per-list-sharing regression check).
3. On Device B, redeem the invite for "List X". **Expect**: Device B now has a "List X" containing Device A's items, alongside Device B's own pre-existing lists (not replacing them, since only one specific list was shared — contrast with 005's whole-device replace behavior, which no longer applies once sharing is per-list).
4. On Device B (a non-owner member), open "List X" and look for a "Delete list" option. **Expect**: it is not offered, on either the context menu or the double-tap actions sheet (FR-020, Edge Case).
5. On Device A (the owner), delete "List X". **Expect**: within a few seconds, "List X" disappears from Device B too (FR-022) — not just unshared, fully removed.

## Story: List rename sync (FR-021)

1. With Device A and Device B both online and both showing a shared list, rename it on Device B (a non-owner member — renaming is not owner-restricted).
2. **Expect**: the new name appears on Device A within a few seconds, without manual refresh.
3. Repeat with both devices in airplane mode: rename the shared list differently on each, then reconnect Device A first, then Device B. **Expect**: both devices converge on whichever rename reached the server later (last-write-wins, matching 005's item-conflict precedent) — no crash, no prompt.

## Story: Duplicating a shared list stays local-only (FR-019, Acceptance Scenario 4)

1. On Device A, duplicate the shared "List X" (any mode).
2. **Expect**: the duplicate is local-only from creation — it does not appear on Device B, and sharing state must be set up again from scratch if the user wants to share the duplicate.

## Regression check (constitution Principle IV)

With every list on a device kept unshared, use the app normally (create, switch, rename, reorder, delete, duplicate lists; add/edit/delete/purchase items; reorder categories per list) with network fully disabled at the OS level. **Expect**: full functionality throughout, no error indicators, and zero attempted network calls — confirming multi-list functionality itself has no server dependency, only explicit per-list sharing does.
