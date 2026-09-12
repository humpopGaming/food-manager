# Feature Specification: Shopping-List Interaction Fixes

**Feature Branch**: `015-shopping-list-interaction`

**Created**: 2026-09-10

**Status**: Draft

**Input**: User description (grilling 2026-09-10, workstream A): "Three shopping-list
interaction gaps. (1) Reordering categories in Manage Categories does not reflect on the
shopping list on return. (3) An item cannot be moved to a category that has no items on
the current list — fix by adding a category dropdown to the existing edit-item sheet,
splitting the name field into `[category ▾] [name]`; the dropdown lists existing
categories only and changing it recategorises the item and records a correction. (4)
Quantity cannot be set when adding an item — add a whole-number quantity field with
increment/decrement immediately before the add button; minimum 1, default 1, always shown
on the row; rework the add bar to the owner's Add Bar spec."

Full decision rationale: [../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md)
§"015".

## Clarifications

### Session 2026-09-10

- Q: Item 1 repro? → A: Categories A,B,C → drag A to bottom in Manage Categories → return
  to the list → still shows A,B,C. Expected B,C,A. It is a stale-state read, not a
  persistence failure.
- Q: Does the edit-sheet dropdown allow creating a new category? → A: No. Existing
  categories only; creation stays in Manage Categories.
- Q: Does changing category via the dropdown record a correction? → A: Yes, same as
  drag-to-recategorise, only when the category actually changed.
- Q: Quantity minimum / default / display? → A: Minimum 1, default 1, always show the
  quantity on the row (including "1").
- Q: Quantity field font? → A: Normal type stack (overrides the pasted Add Bar spec's
  JetBrains Mono). Tabular figures if available.
- Q: Design process? → A: `DESIGN.md` + existing patterns + screenshot approval is
  enough for item 4 and icons; item 3's field split gets a Flutter mock first.

## User Scenarios & Testing *(mandatory)*

### User Story 1 — Category reorder reflects on the list immediately (Priority: P1)

A user reorders their categories and expects the shopping list to show that order the
next time they look at it.

**Independent Test**: With categories A, B, C, open Manage Categories, drag A to the
bottom, go back to the list, add an item to category A. The list shows sections in order
B, C, A.

**Acceptance Scenarios**:

1. **Given** a user has reordered categories in Manage Categories, **When** they return to
   the shopping list, **Then** category sections (and the order new sections appear in as
   items are added) reflect the new order without needing an app restart.
2. **Given** the reorder happened, **When** the app is fully closed and reopened, **Then**
   the order still persists (regression guard — persistence already works).
3. **Given** a shared list, **When** category order changes, **Then** the same
   reflect-on-return behaviour holds.

---

### User Story 2 — Recategorise any item to any category from the edit sheet (Priority: P1)

A user double-taps an item to edit it and can move it to any category — including one that
currently has no items on this list and so isn't shown as a section.

**Independent Test**: Add an item, let it categorise. Double-tap it. The top of the sheet
shows `[category ▾] [name]`. Open the dropdown, pick a category with no items on this
list, press Done. The item now appears under that category section (which now exists).

**Acceptance Scenarios**:

1. **Given** the edit-item sheet is open, **When** the user views the top field, **Then**
   it is a single row of a category dropdown immediately followed by the name field, and
   the dropdown shows the item's current category.
2. **Given** the dropdown is open, **When** the user views it, **Then** it lists every
   existing category (not only categories with items on this list) and offers no "create
   new category" option.
3. **Given** the user selects a different category and presses Done, **When** the sheet
   closes, **Then** the item's category is changed and the list regroups it.
4. **Given** the category was changed to something other than what the app assigned,
   **When** the change commits, **Then** a `CategoryCorrection` is recorded (feeding the
   on-device k-NN model), exactly as drag-to-recategorise does.
5. **Given** the user opens the sheet and presses Done without touching the dropdown,
   **When** it commits, **Then** no correction is recorded and the category is unchanged.
6. **Given** a very long category name and a long item name at 200% font scale on a narrow
   phone, **When** the sheet renders, **Then** the row does not overflow (dropdown
   truncates / name field flexes).

---

### User Story 3 — Set a quantity while adding an item (Priority: P1)

A user adding "3 apples" can set the quantity in the same action, without editing the item
afterwards.

**Independent Test**: On the add bar, type a name, use the + stepper to reach 3, submit.
The row shows the item with quantity 3. Repeat with manual entry of "5". Repeat submitting
without touching the stepper — quantity is 1 and the row shows "1".

**Acceptance Scenarios**:

1. **Given** the add bar, **When** no name is typed, **Then** the quantity field and its
   steppers are at 0.5 opacity and disabled, and the add button is disabled.
2. **Given** a name is typed, **When** the field updates, **Then** quantity field,
   steppers, and add button become enabled with a 150ms transition.
3. **Given** the quantity field shows 1, **When** the user taps −, **Then** nothing
   happens (− is disabled at the minimum of 1).
4. **Given** the user types a non-whole or invalid value ("0", "2.5", "abc", empty),
   **When** the field commits (blur or submit), **Then** it coerces to the nearest valid
   whole number ≥ 1 (or 1 for empty/invalid).
5. **Given** the user submits with quantity N, **When** the item is added, **Then**
   `ShoppingItem.quantity == N` and the row displays N (including "1").
6. **Given** the item is added, **When** focus behaviour is observed, **Then** the name
   field keeps focus, the keyboard stays up, and the quantity resets to 1 (per 014 P1-1).
7. **Given** the keyboard is open, **When** the add bar renders, **Then** it sits directly
   above the keyboard, not hidden behind it.

---

### Edge Cases

- Reorder categories, then delete one of the reordered categories → list still renders in
  the remaining order; no crash.
- Edit-sheet dropdown when the only categories are "Uncategorised" → dropdown shows just
  Uncategorised; selecting it is a no-op.
- Quantity field with a pasted multi-digit number ("100") → accepted as a whole number.
- Add bar at 200% font scale → name field flexes, quantity field stays 96dp fixed, add
  button stays 52dp; row height grows rather than clipping.
- Recategorise an item whose category was itself set by a prior correction → still records
  a new correction (matches drag behaviour; not "smart" about correction history in v1).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The shopping list MUST reflect the current per-list category order whenever
  it is shown, including after returning from Manage Categories within the same session —
  it MUST NOT cache category order for the lifetime of the page.
- **FR-002**: The edit-item sheet MUST present, as its top field, a category dropdown
  immediately followed by the name field on one row.
- **FR-003**: The dropdown MUST list all existing categories and MUST NOT offer category
  creation.
- **FR-004**: Selecting a different category and committing MUST recategorise the item.
- **FR-005**: A committed category change MUST record a `CategoryCorrection` when, and
  only when, the category actually changed — using the same recording path as
  drag-to-recategorise.
- **FR-006**: The edit-sheet top row MUST NOT overflow at `textScaler` 2.0 on a 360dp
  width device.
- **FR-007**: The add bar MUST provide a whole-number quantity field with increment and
  decrement controls, positioned immediately before the add button.
- **FR-008**: Quantity MUST have a minimum of 1, a default of 1, no maximum, and MUST
  reject non-whole input by coercing to the nearest valid whole number ≥ 1.
- **FR-009**: The quantity MUST always be displayed on the item's list row, including when
  it is 1.
- **FR-010**: The quantity field, its steppers, and the add button MUST be disabled (and
  the quantity field shown at 0.5 opacity) until the name field is non-empty, animating
  the enabled transition over ~120ms (`FmMotion.addButtonBg` — see
  `lib/design/tokens/shape.dart` for the ground-truth trace of this value).
- **FR-011**: The add bar MUST be anchored directly above the on-screen keyboard when the
  name field is focused.
- **FR-012**: After a successful add, the quantity MUST reset to 1 (name-field focus and
  keyboard persistence are owned by spec 014 P1-1 but MUST hold here).
- **FR-013**: The add bar's visual implementation MUST follow the owner's Add Bar spec
  (dimensions, states, hairline, theming via tokens) translated to Flutter — see
  PROGRAM-mvp-testability §015 for the full parameter list; the quantity field uses the
  normal type stack, not mono.
- **FR-014**: No change to `ShoppingItem`, `Category`, or any server model — `quantity`
  and `unit` already exist on both sides.
- **FR-015**: The Alexa add path is unchanged — it already parses a quantity slot.

### Key Entities

None changed. `ShoppingItem.quantity` (client `double?`, server `decimal?`) and `unit`
already exist. `CategoryCorrection` recording reuses the existing service.

## Success Criteria *(mandatory)*

- **SC-001**: In the item-1 repro (A,B,C → drag A down → return), the list shows B,C,A
  with no restart. Regression test added.
- **SC-002**: An item can be moved to a previously-empty category via the edit sheet in
  ≤ 3 taps (double-tap, dropdown, category, Done), and the correction is recorded.
- **SC-003**: A user can add an item with a chosen quantity in one add action; the row
  shows the quantity; default-1 adds show "1".
- **SC-004**: Widget tests at `textScaler` 1.0 and 2.0 for the edit sheet and the add bar
  pass with zero overflow.
- **SC-005**: The add bar is never hidden behind the keyboard on any tested device.
- **SC-006**: `flutter test` green. Categorisation-pipeline `integration_test/` suites run
  on the `FoodManager_API35` emulator (item 3 touches the correction path).

## Out of Scope

- Inline category creation from the edit sheet.
- A unit picker on the add bar (unit stays edit-sheet-only).
- Quantity on the list row beyond a simple display (no inline row stepper).
- Any change to drag-to-recategorise behaviour.
- Correction-history intelligence (deciding whether a re-correction "counts").

## Dependencies & Assumptions

- `FmEditItemSheet` (`lib/design/lists/edit_item_sheet.dart`) and `FmAddItemBar`
  (`lib/design/lists/add_item_bar.dart`) exist; `FmAddItemBar` is **not** currently wired
  into `shopping_list_page.dart` (it uses an ad-hoc add row) and must be wired in as part
  of this work.
- `DESIGN.md` is the visual source of truth. A Flutter mock of the edit-sheet field split
  is produced and approved before that part is built.
- Emulator `FoodManager_API35` for the correction-path integration suites.

## Execution Notes

Next: `/speckit.plan`. First workstream in the program — build on `main`, no worktree.
