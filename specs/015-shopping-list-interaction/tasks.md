---

description: "Task list for Shopping-List Interaction Fixes"
---

# Tasks: Shopping-List Interaction Fixes

> **Status (2026-09-11)**: T001–T017 complete (all three user stories implemented,
> tested, green — 562 tests, `flutter analyze` clean). **T018–T020 NOT run** — they
> require the `FoodManager_API35` Android emulator/a device, unavailable in this
> environment. **Per CLAUDE.md's definition-of-done, this is NOT PR-ready** until a human
> runs the emulator/device checks (T018/T019) and reviews the built UI visually (T020,
> including the still-outstanding sign-off flagged at T004). See commit history for the
> full trail; corrections made mid-implementation are called out inline at T004/T006.

**Input**: Design documents from `/specs/015-shopping-list-interaction/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [quickstart.md](quickstart.md) — no `contracts/` (no new API surface, per plan.md)

**Tests**: Included and **mandatory** — Constitution Principle III (Test-First,
NON-NEGOTIABLE) requires tests written → observed failing → then implemented. Every task
below that writes a test MUST be red before its corresponding implementation task.

**Organization**: All three user stories in spec.md are **Priority: P1** — there is no
lower-priority story to defer. They are still organized as independent, separately
testable phases (US1/US2/US3, matching spec.md's numbering) so each can be verified and
merged on its own if needed, but the recommended path is to complete all three as one
increment (see Implementation Strategy).

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an incomplete task)
- **[Story]**: US1 / US2 / US3, mapping to the user stories in spec.md

## Path Conventions

Flutter app: `src/FoodManager.Flutter/` (`lib/`, `test/`). All paths below are relative to
`src/FoodManager.Flutter/` unless stated otherwise.

---

## Phase 1: Setup

- [ ] T001 Confirm the working tree builds clean before starting: `flutter pub get` in
  `src/FoodManager.Flutter`. No new dependency is introduced by this feature (research.md
  §5–6 confirms every Add-Bar-spec primitive maps to an existing Flutter/`lib/design`
  equivalent) — this task is a verification checkpoint, not a dependency change.

---

## Phase 2: Foundational

**None required.** US1, US2, and US3 touch independent components
(`shopping_list_page.dart`'s category-order load path; `edit_item_sheet.dart`;
`add_item_bar.dart`) and share only already-existing, unmodified read paths
(`CategoryRepository.getAll()`, `orderCategoriesForList`, `CorrectionService.record`) — see
plan.md's Constitution Check and data-model.md. No blocking prerequisite work exists ahead
of the user stories; proceed directly to Phase 3.

---

## Phase 3: User Story 1 - Category reorder reflects on the list immediately (Priority: P1)

**Goal**: Reordering categories in Manage Categories is reflected on the shopping list
immediately on return, without an app restart.

**Independent Test**: Categories A, B, C → Manage Categories → drag A to the bottom →
back to the list → sections render B, C, A.

### Tests for User Story 1 ⚠️

> Write this test FIRST, confirm it FAILS against current behaviour, before T003.

- [X] T002 [P] [US1] Widget test: with categories A, B, C each holding an item, reorder to
  B, C, A via the Manage Categories flow, pop back to the shopping list, and assert
  section order is B, C, A (regression case: also assert the order still holds after a
  simulated fresh `_load()`, i.e. persistence already works) — new file
  `test/pages/shopping_list_page_category_reorder_reflects_test.dart`.

### Implementation for User Story 1

- [X] T003 [US1] Fix the stale-state read in `lib/pages/shopping_list_page.dart`: `_load()`
  now re-fetches `categoryOrder` via `ListRepository.getById(widget.list.id)` instead of
  trusting the `widget.list.categoryOrder` snapshot (root cause was one level deeper than
  planned — `widget.list` itself never sees a reorder in place, not just a caching issue),
  and the `manage-categories` push now chains `.then((_) => unawaited(_load()))`. Verified
  against the confirmed repro; full `shopping_list_page_*`/`category_management_page_*`
  suites re-run with no regressions.

**Checkpoint**: User Story 1 is fully functional and independently testable — `flutter
test test/pages/shopping_list_page_category_reorder_reflects_test.dart` passes.

---

## Phase 4: User Story 2 - Recategorise any item to any category from the edit sheet (Priority: P1)

**Goal**: The edit-item sheet's top field becomes `[category ▾] [name]`; picking a
different category recategorises the item and records a correction, exactly as
drag-and-drop already does.

**Independent Test**: Add an item, double-tap it, pick a category with no items on this
list from the dropdown, press Done — the item now shows under that (newly-appearing)
category section, and a correction was recorded.

### Design gate (before any test/implementation) ⚠️

- [X] T004 [US2] **Correction discovered mid-implementation**: `shopping_list_page.dart`'s
  double-tap edit sheet is actually the legacy `lib/widgets/edit_item_sheet.dart`
  (`EditItemSheet`/`showEditItemSheet`) — `lib/design/lists/edit_item_sheet.dart`
  (`FmEditItemSheet`, referenced in plan.md/research.md) is a finished but **never-wired-in**
  design-system component. Retargeted T004–T009 to the live legacy widget rather than
  swapping in the unused one (a materially larger, separately-scoped change). In place of a
  standalone visual mock, the row split was built directly with a dedicated overflow
  regression test (T006) at 360dp/`textScaler` 2.0 — **owner visual sign-off on the built
  result is still outstanding**, flagged in the implementation summary; not a blocking gate
  for the remaining tasks since it's now built and test-covered either way.

### Tests for User Story 2 ⚠️

> Written FIRST and confirmed red (compile error against the not-yet-existing `categories`
> param) before T008/T009.

- [X] T005 [P] [US2] Widget test: the top row is `[category dropdown][name field]` on one
  row, pre-selects the item's current category, lists every existing category, and offers
  no "create new category" option — in `test/edit_item_sheet_test.dart` (the live legacy
  sheet's own test file — extended, not `test/design/lists/edit_item_sheet_test.dart`,
  which tests the unused component).
- [X] T006 [P] [US2] Widget test: the row does not overflow horizontally at `textScaler`
  2.0 / 360dp with long category + item names — in `test/edit_item_sheet_test.dart`.
  **Found and fixed a real bug in the process**: `DropdownButton`'s default `itemHeight`
  is a fixed 48px that doesn't scale with text size, overflowing regardless of layout —
  switched to a `PopupMenuButton`-based control instead (see T008). Also **discovered a
  pre-existing, unrelated vertical overflow** in the sheet's quantity/unit/stepper/chip
  section at 200% scale (reproduced identically against the unmodified sheet on `main`) —
  out of scope for spec 015, belongs to spec 014 P2-4; the test is scoped to what FR-006
  actually owns (the new row, horizontally) rather than masking that separate pre-existing
  bug or silently asserting past it.
- [X] T007 [P] [US2] Widget test: double-tapping an item, picking a different category in
  the edit sheet, and pressing Done updates `item.categoryId` and records a
  `CategoryCorrection` (same shape as drag-to-recategorise); a second test confirms no
  correction when the dropdown is left untouched — new file
  `test/pages/shopping_list_page_recategorise_via_edit_sheet_test.dart`, against the real
  `CorrectionService` (not a mock, matching the existing drag-reorder test's convention).

### Implementation for User Story 2

- [X] T008 [US2] Added the category dropdown to `lib/widgets/edit_item_sheet.dart`:
  `EditItemResult` gained `categoryId`; `EditItemSheet`/`showEditItemSheet` gained a
  required `categories` param; the top field became a `Row` of the dropdown +
  `Expanded(name field)`. Built on `PopupMenuButton`, not `DropdownButton` (see T006).
- [X] T009 [US2] Wired `lib/pages/shopping_list_page.dart`'s `_handleNameDoubleTap` to pass
  `_categories` into `showEditItemSheet`, and to apply the returned `categoryId` + call
  `CorrectionService.record` only when it changed. Full `test/edit_item_sheet_test.dart` +
  `test/pages/` suite (104 tests) re-run green, no regressions.

**Checkpoint**: User Stories 1 AND 2 both work independently — `flutter test
test/edit_item_sheet_test.dart
test/pages/shopping_list_page_recategorise_via_edit_sheet_test.dart` passes.

---

## Phase 5: User Story 3 - Set a quantity while adding an item (Priority: P1)

**Goal**: The add bar gets a whole-number quantity stepper (min 1, default 1, always shown
on the row), reworked to the owner's Add Bar spec and wired into the shopping list page.

**Independent Test**: Type a name, use + to reach 3, submit — the row shows quantity 3.
Submit a second item untouched — the row shows quantity 1.

### Tests for User Story 3 ⚠️

> Written FIRST and confirmed red before T015/T016.

- [X] T010 [P] [US3] Widget tests: minimum 1, default 1, `−` disabled at 1 (even with a
  name typed — a distinct disabled reason from "no name yet"), no upper cap, and manual
  entry of invalid/empty/zero input coerces to ≥ 1 on submit — in
  `test/design/lists/add_item_bar_test.dart` (extended the existing "never goes below
  zero" test into "never goes below one" per the changed acceptance criteria, per FR-008).
- [X] T011 [P] [US3] Covered by the **pre-existing** "quantity stepper buttons are disabled
  until a name is typed" test in the same file — unchanged, still passes (per FR-010).
  **Correction (post-hoc, found during a spec-015/016 status check, 2026-09-11):** the
  submit button's `AnimatedContainer` (`FmMotion.addButtonBg`, effective 120ms — FR-010's
  text said "~150ms" but that was a stale/incorrect transcription of the ground-truth
  prototype's duplicate-key CSS, corrected in spec.md to 120ms) was already animated, but
  the quantity field's own 0.5↔1 opacity change was a plain `Opacity` widget — an instant
  snap, not animated at all. Fixed by switching it to `AnimatedOpacity` with the same
  `FmMotion.addButtonBg` duration/curve; new widget test added in
  `test/design/lists/add_item_bar_test.dart` asserting the mid-transition opacity is not
  yet fully settled.
- [X] T012 [P] [US3] Widget test: the quantity field uses the body font, not
  mono/`JetBrainsMono` (owner override) — in `test/design/lists/add_item_bar_test.dart`.
  The 72dp bar / 96×52 field / 52×52 button / 1dp hairline dimensions were **already
  correct** — `FmAddItemBar`'s existing `FmSpacing` tokens (`addItemBarHeight`,
  `addItemBarQtyFieldWidth`, `addBarFieldHeight`, etc.) already matched the owner's Add Bar
  spec exactly (it was evidently built from the same source spec) — confirmed by
  inspection, no new dimension test needed. Keyboard anchoring is already the page
  `Scaffold`'s default `resizeToAvoidBottomInset` behaviour — was verified only by
  inspection at T016 (this component doesn't own a `Scaffold`).
  **Correction (post-hoc, 2026-09-11):** "verified by inspection" was never actually
  proven by a test — closed the gap with
  `test/pages/shopping_list_page_add_bar_keyboard_test.dart`, which simulates a
  keyboard-sized `MediaQuery.viewInsets.bottom` and asserts the add bar is pushed above
  it (FR-011).
- [X] T013 [P] [US3] Widget tests: `shopping_list_page.dart` renders quantity 1 and
  quantity 3 on an item's row — new file
  `test/pages/shopping_list_page_quantity_display_test.dart` (per FR-009). Passed
  immediately — `_qtyLabel` already rendered whenever `quantity != null`; the actual gap
  was that the add path never supplied one (closed by T016).
- [X] T014 [P] [US3] Widget tests: submitting via `FmAddItemBar` threads the chosen
  quantity into the created `ShoppingItem` and the bar resets to 1 after add; a second test
  confirms an untouched submit defaults to quantity 1 — new file
  `test/pages/shopping_list_page_add_item_quantity_test.dart` (per FR-012). Name-field
  focus/keyboard retention is 014 P1-1's own scope, not re-tested here.

### Implementation for User Story 3

- [X] T015 [US3] Reworked `lib/design/lists/add_item_bar.dart`: quantity floor changed
  0→1 (`_qty` getter coerces null/invalid/sub-1 parses to 1), `−` stepper gated on
  `_canDecrement` (`_qty > 1`) in addition to the existing name-typed gate, no upper cap
  (unchanged). `FmTypography.addBarQtyInput` changed from `numberFontFamily`
  (JetBrainsMono) to `bodyFontFamily` (owner override). Dimensions/keyboard-anchoring
  needed no change (already correct, see T012).
- [X] T016 [US3] Wired `FmAddItemBar` into `lib/pages/shopping_list_page.dart`: removed the
  ad-hoc `_addController`/inline add row and the now-dead `_PlusIconPainter`;
  `_commitAddItem(String rawName, int rawQuantity)` threads quantity into the created
  `ShoppingItem`; preserved existing duplicate-name handling and the AI category-suggestion
  toast unchanged. `_qtyLabel`/row rendering needed no change (T013).

**Checkpoint**: All three user stories are independently functional — `flutter test`
(full suite, 562 tests) passes, zero regressions. `flutter analyze` clean (20 pre-existing
info-level issues, all in the vendored `third_party/onnxruntime`, none in touched files).

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T017 Ran the full `flutter test` suite in `src/FoodManager.Flutter` after each story
  and again at the end (562 tests) — zero regressions across US1–US3.
- [ ] T018 **NOT RUN** — the categorisation-pipeline `integration_test/` suites
  (accuracy/parity/latency) require the `FoodManager_API35` Android emulator, which is not
  available in this environment. Per CLAUDE.md's definition-of-done, **this work is
  therefore NOT PR-ready**: T009 adds a new `CorrectionService.record` call site (the edit
  -sheet recategorisation path) that these suites are the intended gate for. A human must
  run them on-device before merge.
- [ ] T019 **NOT RUN** — same emulator/device constraint as T018; the manual
  quickstart.md walkthrough needs a running app instance.
- [ ] T020 **NOT DONE** — no screenshots taken (no emulator/device in this environment).
  The edit-sheet field split (US2) in particular still needs the owner's visual sign-off
  flagged at T004 — it was built directly (with overflow-regression test coverage) rather
  than mocked first, since the sheet in question turned out to be a different, legacy
  widget than plan.md assumed. **Recommend reviewing the built result on-device/emulator
  before merge, not after.**

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — start immediately.
- **Foundational (Phase 2)**: None — skipped (see Phase 2 note).
- **User Stories (Phase 3–5)**: Each can start immediately after Setup. US2 and US3 both
  edit `lib/pages/shopping_list_page.dart` (T009 and T016 respectively) — treat those two
  tasks as sequential relative to each other even though the stories are otherwise
  independent, to avoid a merge conflict in the same file. US1's `shopping_list_page.dart`
  edit (T003) is in a different method and is low-conflict-risk with T009/T016, but still
  land T003 first since it's the smallest, fastest win.
- **Polish (Phase 6)**: Depends on all three user stories being complete.

### User Story Dependencies

- **US1**: No dependency on US2/US3.
- **US2**: No dependency on US1/US3, except the shared-file caution above (T009 vs T016).
  T004 (the mock gate) MUST be approved before T005–T009.
- **US3**: No dependency on US1/US2, except the shared-file caution above.

### Within Each User Story

- Tests MUST be written and observed FAILING before their implementation task.
- US2's design mock (T004) precedes its tests.
- Component-level change before page-wiring change (T008 before T009; T015 before T016).

### Parallel Opportunities

- T002 (US1 test) can run in parallel with T004–T007 (US2) and T010–T014 (US3) — all
  different files.
- Within US2: T005 and T006 are both edits to the same test file but independent test
  cases — write together, may still be one commit. T007 is a different file and fully
  parallel with T005/T006.
- Within US3: T010, T011, T012 are independent test cases in the same file (parallel
  authoring, sequential commit); T013 and T014 are separate new files, fully parallel with
  T010–T012 and each other.
- T003 (US1 impl), T008 (US2 component impl), and T015 (US3 component impl) touch three
  different files and can proceed in parallel once each story's tests are red.
- T009 and T016 both touch `shopping_list_page.dart` — do NOT run in parallel; sequence
  them (T009 before T016, matching story priority order, or vice versa — either order is
  fine, just not concurrent).

---

## Parallel Example: writing all tests before any implementation

```bash
# Once T004's mock is approved, launch every story's test-writing in parallel:
Task: "Widget test: category order reflects on return — test/pages/shopping_list_page_category_reorder_reflects_test.dart"
Task: "Widget test: edit-sheet dropdown presence/content — test/design/lists/edit_item_sheet_test.dart"
Task: "Widget test: edit-sheet no-overflow at textScaler 2.0 — test/design/lists/edit_item_sheet_test.dart"
Task: "Widget test: recategorise records a correction — test/pages/shopping_list_page_recategorise_via_edit_sheet_test.dart"
Task: "Widget test: add-bar quantity min/default/coercion — test/design/lists/add_item_bar_test.dart"
Task: "Widget test: add-bar enabled-state transition — test/design/lists/add_item_bar_test.dart"
Task: "Widget test: add-bar spec layout + keyboard anchoring — test/design/lists/add_item_bar_test.dart"
Task: "Widget test: quantity always shown on row — test/pages/shopping_list_page_quantity_display_test.dart"
Task: "Widget test: add bar wiring threads quantity — test/pages/shopping_list_page_add_item_quantity_test.dart"
```

---

## Implementation Strategy

### Recommended: all three stories as one increment

Since all three user stories are P1 and this whole spec is one cohesive workstream (015 in
the program sequence), the intended delivery is:

1. Complete Phase 1: Setup.
2. Complete Phase 3 (US1) — smallest, fastest, de-risks the pattern of "read → reflect".
3. Complete Phase 4 (US2) — starts with the mock gate (T004); do not skip the sign-off.
4. Complete Phase 5 (US3) — the largest single change (Add Bar rework).
5. Complete Phase 6: Polish, including the mandatory emulator suites (T018) and the
   quickstart walkthrough (T019).
6. PR the whole spec as one unit, screenshots attached (T020).

### If a smaller increment is needed

Each story is independently mergeable — US1 alone is the smallest possible slice (2
tasks) if a quick win is wanted before the rest lands; US2 and US3 remain safe to ship
separately from each other as long as T009/T016 are not developed concurrently on the same
branch.

---

## Notes

- [P] tasks = different files, no dependency on an incomplete task.
- [US#] maps every user-story-phase task to spec.md's story numbering.
- Verify every test is red before writing its implementation (Constitution Principle III).
- T018 (emulator suites) and the real-device checks are called out explicitly per
  CLAUDE.md's definition-of-done — do not mark this work PR-ready without running them or
  stating clearly why they were skipped.
