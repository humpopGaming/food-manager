---

description: "Task list for 010-unify-list-row-component"
---

# Tasks: Unify List Row Component

**Input**: Design documents from `/specs/010-unify-list-row-component/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/list-row-components.md](contracts/list-row-components.md)

**Tests**: REQUIRED and non-negotiable. Constitution principle III (Test-First) applies: every test task below must be written, run, and observed **failing for the right reason** before the implementation task that follows it. Do not batch tests behind implementation.

**Organization**: Phases 1–2 build the shared design-system foundation (blocking). Phases 3–5 are the spec's three user stories in priority order. Phase 6 is cleanup and verification.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an incomplete task)
- **[Story]**: `[US1]`/`[US2]`/`[US3]` on user-story phases only
- All paths are relative to the repo root; the Flutter app lives at `src/FoodManager.Flutter/`

## Path Conventions

Mobile (Flutter, single project): library code in `src/FoodManager.Flutter/lib/`, tests mirroring it in `src/FoodManager.Flutter/test/`. All `flutter` commands run from `src/FoodManager.Flutter`.

---

## Phase 1: Setup (Design Tokens & File Moves)

**Purpose**: Put the tokens and file names in place that everything else references. No behaviour changes here.

- [x] T001 [P] Add `FmDrag` to `src/FoodManager.Flutter/lib/design/tokens/shape.dart` with `liftScale = 1.03` (moved from the literal in `item_row.dart` and both pages' `_dragProxyDecorator`), `autoScrollEdge = 56`, and `autoScrollMaxVelocity = 720`; document in the file header that the two auto-scroll values have **no prototype source** (confirmed absent in `specs/008-design-system-component-library/extractions/ItemRow.md` §4) and are a mandated Android addition for FR-011, flagged for owner confirmation.
- [x] T002 [P] Add `FmTypography.categoryRowName(FmDensity density)` to `src/FoodManager.Flutter/lib/design/tokens/typography.dart` — uppercase-intent bold label, 1.2 letter-spacing, size driven by the density's `nameSize`; record in the file header that it is derived from the prototype's category row (same "derived, not `.prompt.md`-backed" status as `FmCategoryHeader`) and flagged for confirmation.
- [x] T003 `git mv src/FoodManager.Flutter/lib/design/list/item_row.dart src/FoodManager.Flutter/lib/design/list/list_row.dart` and `git mv src/FoodManager.Flutter/test/design/list/item_row_test.dart src/FoodManager.Flutter/test/design/list/list_row_test.dart`, renaming `FmItemRow`→`FmListRow` and `ItemRowDragGrip`→`FmRowDragGrip` throughout both files plus `lib/design/design.dart` and `lib/design/preview_main.dart`. Pure rename — no prop or behaviour change yet. `flutter test` must be green afterwards.
- [x] T004 Extend `list_row.dart`'s header comment block with the two new translation decisions this feature adds: (a) `FmListRow` deliberately merges the design project's separate `lists/ItemRow` and `lists/CategoryRow` entries, mandated by spec 010 FR-010; (b) `struck` is an app-level item state with no counterpart in `ItemRow.d.ts`'s contract.

**Checkpoint**: `flutter test` green, `flutter analyze` clean, no `FmItemRow` identifier remains in the repo.

---

## Phase 2: Foundational — The Shared Row and the Reorder Engine (BLOCKING)

**Purpose**: Build the two design-system components every user story binds to. Implements contracts L-1…L-13 and C-1…C-11 from `contracts/list-row-components.md`, and decisions D1–D7 from `plan.md`.

**⚠️ CRITICAL**: No page migration (Phase 3+) may begin until this phase's checkpoint passes.

### Tests for `FmListRow` (write first, watch fail)

- [x] T005 [P] In `src/FoodManager.Flutter/test/design/list/list_row_test.dart`, add failing tests for the new configuration surface: L-1 (`showCheckbox: false` renders no checkbox and the title leads the row), L-7 (`titleStyle: category` uppercases the title and applies `FmTypography.categoryRowName`), L-4 (`trailing: locked` renders `FmRowLockedBadge`, no grip, and ignores drag callbacks), and `trailing: none` renders neither.
- [x] T006 [P] In the same file, add failing tests for touch targets: L-2 (checkbox hit area is exactly `FmSpacing.tapTargetMinAndroid` square via `OverflowBox` while the painted box stays `sz.checkboxSize`) and L-3 (grip hit area is `FmSpacing.tapTargetMinAndroid` via `OverflowBox` while the glyph stays `sz.gripSize`) — assert both at `FmDensity.small`, where the row is shorter than 48 dp and the target must overflow.
- [x] T007 [P] In the same file, add failing tests for L-6 (`struck: true, checked: false` strikes the title without applying the checked palette) and L-12 (`onTitleTap`/`onTitleDoubleTap` fire from the title region and do **not** toggle the checkbox).
- [x] T008 [P] In the same file, adapt the existing lifted/displacement tests (L-8, L-9) to read their state from the new `drag: FmRowDrag(...)` prop instead of the flat `lifted`/`liftDy`/`reorderActive`/`displacement` props, and assert the lift transform uses `FmDrag.liftScale` rather than a literal.

### Implementation of `FmListRow`

- [x] T009 In `src/FoodManager.Flutter/lib/design/list/list_row.dart`, add `FmRowTitleStyle` and `FmRowTrailing` enums and rework `FmListRow`'s constructor to the signature in `contracts/list-row-components.md` §1 (`title`, `titleStyle`, `qty`, `note`, `showCheckbox`, `checked`, `struck`, `trailing`, `density`, `onToggle`, `onTitleTap`, `onTitleDoubleTap`, `drag`), keeping every existing visual behaviour (L-5, L-8, L-9, L-13) intact.
- [x] T010 In the same file, wrap `FmRowDragGrip` in an `OverflowBox` forcing `FmSpacing.tapTargetMinAndroid` in both axes while the painted glyph stays `size`, mirroring the existing `_Checkbox` pattern (FR-004, L-3).
- [x] T011 Move `_LockedBadge` and `_PadlockPainter` out of `src/FoodManager.Flutter/lib/pages/category_management_page.dart` into `list_row.dart` as public `FmRowLockedBadge` + private `_PadlockPainter`, restyled onto `FmColors.surfaceLocked`/`FmColors.border`/`FmColors.textFaint` (no `AppColors`), and render it for `trailing: FmRowTrailing.locked`.
- [x] T012 In the same file, attach `onTitleTap`/`onTitleDoubleTap` to the title/qty/note region **inside** the same subtree as the long-press drag detector and as a sibling of the checkbox, so L-10 (checkbox never starts a drag) and L-12 both hold.

### Tests for `FmReorderableRowList` (write first, watch fail)

- [x] T013 [P] Create `src/FoodManager.Flutter/test/design/list/reorderable_row_list_test.dart` with a reusable harness that mounts `FmReorderableRowList` over a fixed list of labelled fixed-height rows and records `onReorder` calls. Add the failing **contract-pinning test C-1**: a long-press drag from row 1 down past row 3 emits `onReorder(1, 4)` — i.e. `newIndex` in `ReorderableListView`'s pre-removal convention. This test is the guarantee that both pages' existing `_handleReorder` keeps working; write it before any engine code exists.
- [x] T014 [P] In the same file, add failing tests for C-2 (`canDrag(index) == false` → long-press lifts nothing and the builder receives `FmRowDrag.disabled`), C-4 (release at the origin emits nothing), and C-11 (`onDragStarted` fires once with the origin index).
- [x] T015 [P] In the same file, add failing tests for C-3 (release over a row where `canDropAt` is false emits **no** `onReorder`) and C-5 (rows strictly between origin and target that pass `canDrag` receive `displacement == ±draggedRowHeight`; rows failing `canDrag` receive `0`).
- [x] T016 [P] In the same file, add a failing test for C-10 using rows of deliberately mixed heights (tall "header" rows interleaved with short rows), asserting the drop index is resolved from real geometry rather than a uniform row height.
- [x] T017 [P] In the same file, add failing tests for C-6/C-7 (auto-scroll): drag to within `FmDrag.autoScrollEdge` of the bottom of a list taller than the viewport, pump frames, and assert the `ScrollController` offset advances and then stops at `maxScrollExtent`; assert it stops when the pointer leaves the edge band.
- [x] T018 [P] In the same file, add failing tests for C-8 (`didChangeMetrics` mid-drag cancels: no `onReorder`, no exception) and C-9 (disposing mid-drag tears down cleanly with no leaked ticker).

### Implementation of `FmReorderableRowList`

- [x] T019 Create `src/FoodManager.Flutter/lib/design/list/reorderable_row_list.dart` with the immutable `FmRowDrag` value type (fields and `const FmRowDrag.disabled` per `data-model.md` §3) and the `FmReorderableRowList` widget shell per `contracts/list-row-components.md` §2 — a `StatefulWidget` owning its own `ScrollController` and rendering a `ListView.builder` that registers a `GlobalKey` per built row into the geometry registry (`data-model.md` §5).
- [x] T020 In the same file, implement the drag session state machine (`data-model.md` §4): long-press start captures `originIndex`, the dragged row's measured `RenderBox` height, and the press global Y; move updates track `pointerGlobalY` and recompute `liftDy`; cancel/dispose route through a single `_cancelDrag()`.
- [x] T021 In the same file, implement geometric drop resolution (D3/R1): on each update, walk the geometry registry for currently-mounted rows, find the one whose global bounds contain `pointerGlobalY`, filter it through `canDropAt` (defaulting to `canDrag`), and store it as `targetIndex` (or `null` when invalid). Emit `onReorder(originIndex, targetIndex)` on release using the `ReorderableListView` index convention pinned by T013.
- [x] T022 In the same file, implement sibling displacement: rows strictly between origin and target that satisfy `canDrag` receive `±rowHeight`; all others receive `0`; `reorderActive` is true for every row while a session is live so `FmMotion.displace` drives the transition.
- [x] T023 In the same file, implement edge auto-scroll (D6): a `Ticker` via `SingleTickerProviderStateMixin` that runs while the pointer sits within `FmDrag.autoScrollEdge` of the viewport edge, advancing `controller.jumpTo` by a proximity-ramped velocity up to `FmDrag.autoScrollMaxVelocity`, clamped to the scroll extents, accumulating `accumulatedScrollDelta` into `liftDy` and re-resolving `targetIndex` each tick.
- [x] T024 In the same file, register the state as a `WidgetsBindingObserver` and cancel any in-flight drag from `didChangeMetrics`, and again from `dispose()` (D7, FR-013).
- [x] T025 Update `src/FoodManager.Flutter/lib/design/design.dart`: export `list/list_row.dart` (hiding `FmRowDragGrip`) and `list/reorderable_row_list.dart`, and rewrite the library doc comment's status line — it currently says "Not yet consumed by `lib/pages/`", which this feature makes false — noting the deliberate `ItemRow`+`CategoryRow` merge.

**Checkpoint**: `flutter test test/design/list` fully green; `flutter analyze` clean; both components usable without any page change.

---

## Phase 3: User Story 1 — Reliable drag-to-reorder on both list screens (Priority: P1) 🎯 MVP

**Goal**: Both screens reorder with the prototype's long-press+pan mechanics, preserving cross-category recategorize on the shopping list and locked-row protection on the category screen.

**Independent Test**: On the category screen, long-press-drag a category to a new position and confirm it persists across a back-and-return. On the shopping list, do the same within a category, then drag an item into a different category's section and confirm it adopts that category. Confirm both screens feel identical.

### Characterisation & behaviour tests (write first, watch fail)

- [x] T026 [P] [US1] Create `src/FoodManager.Flutter/test/pages/category_management_page_test.dart` (no test file exists for this page today — see research R8). Add a failing test that long-press-dragging a category's row reorders `_categories` and calls `ListRepository.setCategoryOrder` with the new id order.
- [x] T027 [P] [US1] In the same file, add failing tests for the locked row: the "Uncategorised" row renders `FmRowLockedBadge` and no grip; a long-press drag on it does nothing; dragging another category below it clamps so "Uncategorised" stays last (FR-009, spec edge case).
- [x] T028 [P] [US1] Create `src/FoodManager.Flutter/test/pages/shopping_list_page_reorder_test.dart` with a failing test that a drag within one category reorders the item and persists via `ShoppingListRepository.saveAll`.
- [x] T029 [P] [US1] In the same file, add the failing cross-category test (FR-008, the deliberate deviation from the prototype): dragging an item into another category's section changes its `categoryId` **and** records a `CategoryCorrection` through `CorrectionService` with the original and corrected category ids.
- [x] T030 [P] [US1] In the same file, add failing tests for invalid drops (FR-012): releasing over the "Show checked items" header, over the auto-delete notice, or over the footer spacer leaves the item exactly where it was and writes nothing.
- [x] T030a [P] [US1] In `src/FoodManager.Flutter/test/pages/shopping_list_page_reorder_test.dart`, add failing tests for the spec's swipe-vs-drag edge case (FR-006/FR-007, gap flagged by `/speckit.analyze` finding E1): (a) a horizontal drag-and-release started on the title/qty/note region — the same zone the long-press detector wraps — is consumed as a `Dismissible` swipe (check-off or delete fires, per direction) and does **not** lift the row or call `onReorder`; (b) a long-press-then-vertical-pan does **not** trigger `confirmDismiss`/`onDismissed`. Drive both with `WidgetTester.drag`/`startGesture` at realistic slop/velocity, not just a single `pump`, since gesture-arena resolution depends on the first several pixels of movement.
- [x] T030b [P] [US1] In `src/FoodManager.Flutter/test/pages/category_management_page_test.dart`, add the same pair of failing tests as T030a, scoped to a non-locked category row (the category screen's `Dismissible` covers delete only, so only the "swipe doesn't start a drag" and "long-press-drag doesn't fire delete" directions apply).

### Implementation

- [x] T031 [US1] In `src/FoodManager.Flutter/lib/pages/category_management_page.dart`, replace `ReorderableListView.builder` with `FmReorderableRowList`, passing `canDrag: (i) => !_isLocked(_categories[i])` and `onReorder: _handleReorder` (which stays unchanged, keeping its locked clamp as a redundant guard per research R3), and delete `_dragProxyDecorator` and the `_draggingCategoryId` field.
- [x] T032 [US1] In the same file, replace `_categoryRow` with an `FmListRow` built from the `FmRowDrag` the engine supplies: `titleStyle: FmRowTitleStyle.category`, `showCheckbox: false`, `trailing:` `locked` for Uncategorised else `grip`, `density` from the existing `ListItemSize` mapping, `onTitleTap`/`onTitleDoubleTap` wired to the existing `_handleNameSingleTap`/`_handleNameDoubleTap`. Keep the outer `Dismissible` exactly as it is, restyling its background to `FmColors.red` (D10).
- [x] T033 [US1] In `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, replace `ReorderableListView.builder` with `FmReorderableRowList`, passing `canDrag: (i) => rows[i] is _ItemRow`, `canDropAt: (i) => rows[i] is _ItemRow || rows[i] is _HeaderRow` (D4 — a header means "first item of that category", which `_handleReorder` already resolves), `onDragStarted: (_) => HapticFeedback.lightImpact()`, and `onReorder: (o, n) => _handleReorder(rows, o, n)`. Delete `_dragProxyDecorator` and the `_draggingItemId` field. **`_handleReorder` and `_applyReorder` must not be edited** — any diff to them means contract C-1 was not honoured.
- [x] T034 [US1] In the same file, replace `_itemRow`'s inner content with `FmListRow` (`showCheckbox: true`, `trailing: FmRowTrailing.grip`, `qty` composed from `item.quantity`/`item.unit`, `note`, `struck: item.isStruck`, `checked: item.isPurchased`, `drag:` the engine-supplied `FmRowDrag`, tap callbacks wired to `_handleNameSingleTap`/`_handleNameDoubleTap`), keeping the outer `Dismissible` and its `confirmDismiss` logic unchanged and restyling its two backgrounds to `FmColors.green`/`FmColors.red`. Delete `_checkbox`, `_itemLabels`, and `_dragHandle`.
- [x] T035 [US1] In the same file, replace `_categoryHeader` with the existing `FmCategoryHeader` from the design barrel, closing the last legacy-styled element in the list body (D8).

**Checkpoint**: US1 tests green; both screens reorder identically; cross-category recategorize, locked-row protection, and swipe/drag gesture-arena separation (T030a/T030b) all verified by test.

---

## Phase 4: User Story 2 — Easier checkbox tapping on the shopping list (Priority: P2)

**Goal**: The shopping list's checkbox has a real 48 dp target at every density, with no change to its rendered size — including on checked/purchased rows, which stop using bespoke row code entirely.

**Independent Test**: Tap slightly off-centre from an item's checkbox glyph at each of the three density settings; it toggles every time, and the glyph's rendered size is unchanged.

### Tests (write first, watch fail)

- [x] T036 [P] [US2] Create `src/FoodManager.Flutter/test/pages/shopping_list_page_checked_row_test.dart` with a failing test asserting the checked/purchased section renders `FmListRow` instances (`checked: true`, `trailing: FmRowTrailing.none`, no `FmRowDragGrip`) rather than any page-local row widget (FR-010, clarification 1).
- [x] T037 [P] [US2] In the same file, add a failing test that tapping a checked row's checkbox un-purchases the item, and that a long-press on a checked row starts no drag (L-5).
- [x] T038 [P] [US2] In `src/FoodManager.Flutter/test/pages/shopping_list_page_reorder_test.dart`, add a failing test that tapping `FmSpacing.tapTargetMinAndroid / 2 - 2` px off the checkbox centre at `FmDensity.small` still toggles the item (FR-005, SC-002).

### Implementation

- [x] T039 [US2] In `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, delete `_checkedItemRow` and render `_CheckedItemRow` entries through the same `FmListRow` path with `checked: true`, `struck: true`, `trailing: FmRowTrailing.none`, and `drag: FmRowDrag.disabled`, keeping the delete-only `Dismissible` wrapper.
- [x] T040 [US2] In the same file, restyle the remaining non-row list furniture — the checked-section header, the "All checked items are auto deleted" notice, the "Everything's grabbed." notice — onto `FmColors`/`FmTypography` tokens so no `AppColors` reference survives inside the list body.

**Checkpoint**: US2 tests green; one row component now renders every row on the shopping list.

---

## Phase 5: User Story 3 — Standard navigation on the category management screen (Priority: P3)

**Goal**: The category screen gets an ordinary `AppBar` with a title and automatic back button; the "DOUBLE-TAP TO EDIT" hint becomes a banner beneath it.

**Independent Test**: Open "Manage categories" from the shopping list menu; a titled app bar with a working back button is present, and the hint is still visible directly below it.

### Tests (write first, watch fail)

- [x] T041 [P] [US3] In `src/FoodManager.Flutter/test/pages/category_management_page_test.dart`, add a failing test that the page renders an `AppBar` titled "Manage Categories" and a `BackButton`, and that tapping the back button pops the route (FR-001, spec AS-1).
- [x] T042 [P] [US3] In the same file, add a failing test that "DOUBLE-TAP TO EDIT" is still rendered, positioned below the `AppBar` and above the list (FR-002, spec AS-2).

### Implementation

- [x] T043 [US3] In `src/FoodManager.Flutter/lib/pages/category_management_page.dart`, add `appBar: AppBar(title: const Text('Manage Categories'))` to the `Scaffold` — matching the existing `'Manage categories'` popup-menu entry on the shopping list screen that navigates here (`/speckit.analyze` finding U1) — with no explicit `leading`, so the `MaterialPageRoute` push supplies the back button automatically, and re-home the hint into a slim banner `Container` directly below it, restyled onto `FmColors.textMuted`/`FmColors.borderSubtle`.
- [x] T044 [US3] In the same file, restyle the remaining page chrome — the toast and the add-category bar — onto design tokens, and remove the now-unused `../theme.dart` import if nothing else in the file needs it.

**Checkpoint**: All three user stories complete and independently verified.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [x] T045 [P] Grep `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart` and `category_management_page.dart` for `AppColors`, `ReorderableListView`, `ReorderableDelayedDragStartListener`, `_dragProxyDecorator`, and `_dragging` — every hit inside the list/row region must be gone (spec 008 FR-010, plan contract §4). Record any deliberate remainder (e.g. dialogs still on `AppColors`) in the PR description.
- [x] T046 [P] Update `src/FoodManager.Flutter/lib/design/preview_main.dart` (and any Widgetbook use-cases) to exercise `FmListRow`'s four real configurations — unchecked item, checked item, reorderable category, locked category — plus a live `FmReorderableRowList` (spec 008 FR-005c: use-cases must be interactive, with prototype-style demo data).
- [x] T047 Run the full suite from `src/FoodManager.Flutter`: `flutter test` and `flutter analyze`. Both must be clean before the emulator pass.
- [ ] T048 Emulator verification on `FoodManager_API35` via `./deploy/run.ps1`, walking the 10-point manual checklist in [quickstart.md](quickstart.md) — in particular the three density settings (FR-004/FR-005), the auto-scroll feel (T001's un-sourced token values are confirmed or adjusted here), and mid-drag rotation (FR-013).
- [ ] T049 If the auto-scroll feel needed adjusting in T048, update `FmDrag.autoScrollEdge`/`autoScrollMaxVelocity` in `src/FoodManager.Flutter/lib/design/tokens/shape.dart` and note the on-device-tuned final values in the file header, so the "no prototype source" flag records how the values were actually settled.

---

## Dependencies & Execution Order

```text
Phase 1 (Setup: tokens + rename)
        ↓
Phase 2 (Foundational: FmListRow + FmReorderableRowList)   ← BLOCKING
        ↓
Phase 3 (US1, P1 — drag on both screens)   ← MVP
        ↓
Phase 4 (US2, P2 — checkbox + checked rows)   depends on US1's page migration
        ↓
Phase 5 (US3, P3 — category AppBar)   independent of US2; only needs Phase 2
        ↓
Phase 6 (Polish, emulator verification)
```

- **US1 → US2**: US2 edits the same `shopping_list_page.dart` regions US1 rewrites; sequencing them avoids a merge fight in one file.
- **US3 is independent of US2**: it touches only `category_management_page.dart`'s chrome and can be done any time after Phase 2 (it does share a file with US1's T031/T032, so run it after those land).
- Within Phase 2, all test tasks (T005–T008, T013–T018) are parallelisable; the implementation tasks that follow each block are sequential because they share a file.

## Parallel Execution Examples

```text
Phase 2 row tests:     T005, T006, T007, T008          (same file — merge carefully, or run sequentially)
Phase 2 engine tests:  T013, T014, T015, T016, T017, T018
Phase 3 tests:         T026, T027, T030b (category file)  ∥  T028, T029, T030, T030a (shopping file)
Phase 4 tests:         T036, T037  ∥  T038
Phase 5 tests:         T041, T042
Polish:                T045 ∥ T046
```

## Implementation Strategy

**MVP = Phases 1–3.** That delivers the feature's actual complaint-driver: one row component, one drag engine, both screens reordering identically, with cross-category recategorize and locked-row protection intact. US2 and US3 are small, independently shippable increments on top.

**Test-first discipline**: each `[P]`-marked test task in a phase must be committed (or at least run and seen red) before the implementation tasks in that same phase begin. The single most important test in the feature is **T013 (contract C-1)** — it is what proves the new engine can be dropped in without touching the cross-category recategorize logic.
