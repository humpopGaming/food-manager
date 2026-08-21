# Quickstart: Unify List Row Component

**Feature**: 010-unify-list-row-component

## Working directory

All Flutter commands run from `src/FoodManager.Flutter`.

```powershell
cd src/FoodManager.Flutter
flutter pub get
```

## Test loop (this is the loop — Test-First is non-negotiable)

```powershell
flutter test                                              # everything
flutter test test/design/list                             # the row + engine components
flutter test test/design/list/reorderable_row_list_test.dart
flutter test test/pages/category_management_page_test.dart
```

Write the test, watch it fail for the right reason, then implement. `tasks.md` orders the work this way; do not reorder it.

## Running on the emulator

```powershell
./deploy/run.ps1              # boots FoodManager_API35 if needed, builds, installs, launches
./deploy/deploy-flutter.ps1   # emulator already running
```

Manual verification checklist (matches the spec's acceptance scenarios):

1. Category screen: back button + title present; "DOUBLE-TAP TO EDIT" banner sits below the app bar.
2. Category screen: long-press-drag a category to a new spot → order persists after back-and-return.
3. Category screen: try to drag "Uncategorised" → nothing lifts; it shows the LOCKED badge and stays last.
4. Shopping list: long-press-drag an item within its category → reorders and persists.
5. Shopping list: drag an item into a **different** category's section → it adopts that category, and the "sorted into" learning is recorded (verify by re-adding the same item name later).
6. Shopping list: drag toward the top/bottom edge of a long list → the list auto-scrolls.
7. Shopping list: drop a dragged item over the "Show checked items" header → it snaps back where it was.
8. Both screens, all three density settings (Settings > List item size): the grip and the checkbox are still easy to hit — this is the FR-004/FR-005 48 dp check.
9. Both screens: swipe-left to delete and (shopping list) swipe-right to check still work, and never trigger a drag.
10. Rotate the device mid-drag → the drag cancels cleanly, no row stuck lifted.

## Spec-kit scripts in this worktree

The git branch is `worktree-unify-list-row-component`, which fails spec-kit's `NNN-feature-name` branch validation. Prefix the environment variable:

```powershell
$env:SPECIFY_FEATURE = '010-unify-list-row-component'
powershell -File .specify/scripts/powershell/check-prerequisites.ps1 -Json -PathsOnly
```

## Design source of truth

Ground truth is the Claude Design prototype project `766524e8-d2c7-4bfd-afa8-538a20382724`, file `Food Manager.dc.html` (read via the DesignSync tool). The prior design-system project `13df384c-…` is retired — do not restore values from it. Existing translation decisions are recorded in the header comments of `lib/design/list/*.dart` and `lib/design/tokens/*.dart`; **add to those headers** for anything new (notably the auto-scroll tokens, which have no prototype source, and the `ItemRow`+`CategoryRow` merge).
