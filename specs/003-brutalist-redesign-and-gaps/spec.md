# Feature Specification: Brutalist Redesign + Functional Gaps

**Feature Branch**: `003-brutalist-redesign-and-gaps`

**Created**: 2026-07-09

**Status**: Implemented (retroactive — written after the change landed on `main`; see note under Assumptions)

**Input**: User description: "Redesign the application to follow the supplied design (`specs/design/design.html`, visual language captured in `specs/design/visual-design-spec.md`). The new design implies additional functionality not currently in the app; that functionality should be added alongside the restyle. In particular, the checked-items auto-delete timer exists as a Settings option but is not wired to actually remove items — it must be wired up."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Auto-categorised Add with Feedback (Priority: P1)

A user types an item name into the bottom bar. The app title-cases it, auto-assigns a category via the existing on-device model, and confirms which category it landed in.

**Why this priority**: Core add loop; the confirmation toast is the only user-visible signal that categorisation happened, which matters more once items are also organised into a collapsible checked section.

**Independent Test**: Type "milk", confirm, see "Milk" appear under "Dairy" with a "Sorted into Dairy" toast.

**Acceptance Scenarios**:

1. **Given** the shopping list screen, **When** the user types "milk" and presses Enter/+, **Then** the item is added as "Milk" (title-cased), grouped under its assigned category, and a toast reads "Sorted into {category}".
2. **Given** a new item, **When** it is added, **Then** it starts unchecked, not struck through, with no quantity/unit/note.

---

### User Story 2 - Independent Strike-through vs. Check-off (Priority: P1)

A user wants to mentally flag an item ("I'm not sure I need this") without removing it from the active list, separately from actually checking it off while shopping.

**Why this priority**: The prior build only had a single tap-to-check interaction; the new design requires two distinct, independently-toggleable states.

**Independent Test**: Single-tap an item's name — it strikes through but stays in its category section and unchecked. Tap the checkbox — it moves into the collapsed checked section.

**Acceptance Scenarios**:

1. **Given** an unchecked item, **When** the user single-taps its name or note, **Then** the text becomes struck-through and grey, and the item remains unchecked and in place.
2. **Given** a struck-through item, **When** the user single-taps it again, **Then** the strike-through is removed.
3. **Given** any item (struck or not), **When** the user taps its checkbox, **Then** it is marked checked and moves into the collapsed checked-items section, independent of its strike-through state.

---

### User Story 3 - Edit Item Details via Bottom Sheet (Priority: P2)

A user double-taps an item to adjust its quantity, unit, or add a note, without leaving the shopping list screen.

**Why this priority**: Quantity/unit/note editing previously required navigating to a full page; the new design specifies an in-place bottom sheet, which is a genuinely new interaction pattern for the app.

**Independent Test**: Double-tap an item, adjust quantity with the +/- steppers and a unit chip, add a note, tap Done, and confirm the row reflects the change.

**Acceptance Scenarios**:

1. **Given** the shopping list, **When** the user double-taps an item's name/note, **Then** a bottom sheet opens pre-filled with that item's name, quantity, unit, and note.
2. **Given** the sheet is open, **When** the user taps a unit chip (L, kg, mL, g), **Then** the unit field updates to that value.
3. **Given** the sheet is open, **When** the user taps Done, **Then** the item's name, quantity, unit, and note are saved and the sheet closes.
4. **Given** the sheet is open, **When** the user drags the handle down past a threshold, or taps the backdrop, **Then** the sheet closes without saving.

---

### User Story 4 - Swipe Right to Check, Swipe Left to Delete (Priority: P1)

A user can check an item off with a right swipe or remove it with a left swipe, each with distinct visual feedback.

**Why this priority**: The prior build treated both swipe directions as delete; the new design assigns them different actions, which changes expected behaviour for existing users.

**Independent Test**: Swipe an item right past the threshold — it checks off (green reveal). Swipe a different item left past the threshold — it deletes (red reveal) and an undo toast appears.

**Acceptance Scenarios**:

1. **Given** an unchecked item, **When** the user swipes it right past the threshold, **Then** it is marked checked and moves into the checked section.
2. **Given** any visible item, **When** the user swipes it left past the threshold, **Then** it is removed immediately and a 4-second "removed / Undo" toast appears.
3. **Given** the undo toast is visible, **When** the user taps it before it expires, **Then** the item is reinserted at its original position.
4. **Given** the undo toast expires unactioned, **When** the 4 seconds elapse, **Then** the deletion becomes permanent.

---

### User Story 5 - Checked Items Collapse and Auto-delete (Priority: P1)

Checked items get out of the way of active shopping by collapsing into a single toggle row, and are automatically cleaned up after a user-configured delay.

**Why this priority**: This closes the one gap explicitly flagged as "not yet implemented" prior to this work — the auto-delete setting existed but did nothing.

**Independent Test**: Check several items, confirm they disappear from their category sections into a "(N) Show/Hide checked items" row; set the auto-delete timer to 5 minutes in Settings, wait past that interval, confirm the checked items are removed automatically without user action.

**Acceptance Scenarios**:

1. **Given** one or more checked items, **When** viewing the shopping list, **Then** they are hidden from their category sections and represented by a single "(N) Show/Hide checked items" row.
2. **Given** the checked section is expanded, **When** the user views it, **Then** each checked item still supports swipe-to-delete and tap-to-uncheck, but not drag-reorder, and a reminder of the current auto-delete interval is shown.
3. **Given** an item has been checked for longer than the configured auto-delete interval, **When** the periodic sweep runs, **Then** the item is deleted from the list without user interaction.
4. **Given** the user unchecks an item, **When** it returns to its category section, **Then** its auto-delete clock is cleared (it will not be swept later based on a prior checked time).

---

### User Story 6 - Category Management: Swipe Delete, Reorder, Locked Default (Priority: P2)

A user manages categories with swipe-to-delete (auto-reassigning items, no confirmation dialog), drag-to-reorder, and a permanently locked "Uncategorised" category.

**Why this priority**: Drag-reorder was present in the view-model but never wired to the Categories page; delete previously required a confirmation dialog the new design removes in favour of an undo-style toast pattern (consistent with the shopping list's swipe-delete).

**Independent Test**: Swipe-delete a category with items in it — items land in Uncategorised and a toast confirms it, with no dialog shown. Drag two categories to reorder them and confirm the Shopping List section order updates to match.

**Acceptance Scenarios**:

1. **Given** a non-default category, **When** the user swipes it left past the threshold, **Then** it is deleted immediately (no confirmation prompt), its items are reassigned to "Uncategorised", and a "{Category} moved to Uncategorised" toast appears.
2. **Given** the "Uncategorised" category, **When** the user attempts to swipe, edit, or drag it, **Then** none of those actions are available, and it displays a "Default" badge instead of the edit pencil.
3. **Given** multiple categories, **When** the user long-presses and drags one to a new position, **Then** the category order updates and is reflected immediately on the Shopping List screen's section order.
4. **Given** a new category is created, **When** it is added, **Then** a "{Category} added" toast confirms it and it is inserted above the locked Uncategorised row.

---

### User Story 7 - Visual Redesign (Priority: P3)

The app adopts the supplied brutalist deep-green/electric-yellow visual language consistently across all three screens.

**Why this priority**: Cosmetic relative to the functional stories above, but was the explicit trigger for this work.

**Independent Test**: Visually compare each screen against `specs/design/visual-design-spec.md` — deep-green category banners/tab bar, electric-yellow badges/CTAs/toasts, sharp corners except pill CTAs.

**Acceptance Scenarios**:

1. **Given** any screen, **When** the user views it, **Then** the primary colour is deep green (`#1B5E20`) and accent/CTA elements are electric yellow (`#FFD600`), applied via shared style resources rather than per-page hardcoding.
2. **Given** any `Border`/`Button` element, **When** rendered, **Then** it has sharp (0px) corners unless it is a primary CTA (Add Item / Add Category / Done), which is fully pill-shaped.

---

### Edge Cases

- What happens when an item is checked, then unchecked, then re-checked? → `CheckedAt` is re-stamped on each transition to checked; only the most recent checked time counts toward auto-delete.
- What happens if the user navigates away from the shopping list mid-undo-window? → Existing behaviour retained: the pending undo is committed (deletion becomes permanent) on navigating away.
- What happens if a double-tap lands but the single-tap timer already fired? → The single-tap strike-through action is deferred ~260ms; a following double-tap within that window cancels the pending strike-through and opens the edit sheet instead, so both never fire for the same gesture.
- What happens to auto-delete while the app is closed? → The sweep only runs while the Shopping List page is active (foreground timer); items are swept retroactively on next visit once their checked time exceeds the interval — there is no background/OS-level scheduled task.
- What happens when dragging the locked Uncategorised category row? → Drag is disabled for that row (`CanDrag` bound to `!IsLocked`), and it cannot be a drop target for other categories reordering past it in a way that would move it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST title-case new item names on add and show a "Sorted into {category}" toast confirming the auto-assigned category.
- **FR-002**: The system MUST support an item strike-through state (`IsStruck`) that is independent of its checked state (`IsPurchased`), toggled by a single tap on the item's name/note.
- **FR-003**: The system MUST open an edit-details bottom sheet on double-tap of an item's name/note, allowing edits to name, quantity, unit, and note, dismissible via Done, backdrop tap, or handle drag-down.
- **FR-004**: The system MUST check an item off on right-swipe-past-threshold and delete it (with a 4-second undo toast) on left-swipe-past-threshold.
- **FR-005**: The system MUST hide checked items from their category sections and present them under a single collapsible "(N) Show/Hide checked items" row.
- **FR-006**: The system MUST record a checked timestamp (`CheckedAt`) whenever an item transitions to checked, and clear it when the item is unchecked.
- **FR-007**: The system MUST periodically (while the shopping list is open) sweep and permanently delete checked items whose checked timestamp exceeds the user-configured auto-delete interval (Settings: 5/10/20/30 minutes, default 10).
- **FR-008**: The Settings screen MUST expose the auto-delete interval and a list item size (Small/Medium/Large) as persisted, navigable options, alongside the existing read-only app version.
- **FR-009**: The Categories screen MUST delete a non-default category on swipe-left-past-threshold with no confirmation dialog, reassigning its items to "Uncategorised" and showing a "{Category} moved to Uncategorised" toast.
- **FR-010**: The Categories screen MUST support drag-and-drop reordering of categories, persisting the new order and reflecting it in the Shopping List screen's section order.
- **FR-011**: The "Uncategorised" category MUST remain permanently locked: not draggable, not deletable, not renameable, and visually marked with a "Default" badge.
- **FR-012**: Creating a category MUST show a "{Category} added" toast and insert the new category directly above the locked Uncategorised row.
- **FR-013**: All three screens MUST use the brutalist visual language from `specs/design/visual-design-spec.md` (deep-green/electric-yellow palette, sharp corners except pill CTAs) via shared, reusable style resources.
- **FR-014**: The system MUST continue to support existing drag-reorder-within-category and cross-category drag-recategorisation of shopping list items (unchanged from prior behaviour).

### Key Entities

- **Shopping List Item**: adds `Note` (string, optional), `IsStruck` (bool, independent single-tap state), `CheckedAt` (nullable timestamp, drives auto-delete) to the existing name/quantity/unit/category/checked/timestamps model.
- **App Settings**: adds `AutoDeleteMinutes` (enum: Five/Ten/Twenty/Thirty, default Ten) and `ListItemSize` (enum: Small/Medium/Large, default Medium), both `Preferences`-backed like existing settings.
- **Category**: unchanged shape; behaviour around deletion/reorder changes per FR-009–FR-012.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Checked items left unattended past the configured auto-delete interval are removed without any user action, closing the previously-flagged gap.
- **SC-002**: A user can distinguish "flagged but not bought" (strike-through) from "bought" (checked/collapsed) without any extra taps beyond the single tap / checkbox tap already required.
- **SC-003**: Editing quantity/unit/note takes at most one double-tap + sheet interaction, with no full-page navigation.
- **SC-004**: Category deletion and reordering require no confirmation dialogs and no more than a single swipe or drag gesture.
- **SC-005**: All three screens read as visually consistent with `specs/design/visual-design-spec.md` when compared side-by-side.

## Assumptions

- **This spec was written after implementation**, at the user's request, rather than before it — the normal spec-first flow (spec → plan → tasks → implement) was not followed for this change. It documents what was built on top of `002-v1-local-shopping-list` so the repo has an accurate source of truth going forward; future changes to this area should go back to spec-first.
- `specs/design/design.html` is a bundled/compressed React-artifact export that could not be practically decoded with available tooling; the visual language was instead sourced from (and is now fully reflected in) `specs/design/visual-design-spec.md`.
- The auto-delete sweep is a foreground timer tied to the Shopping List page's lifecycle, not a background OS task — consistent with the app's fully local, no-backend architecture established in `002-v1-local-shopping-list`.
- `ListItemSize` (Small/Medium/Large) is persisted as a setting but does not yet drive actual row-height/type-scale changes in the UI — the setting exists and is readable, but wiring it into row templates was not part of this pass and is a follow-up.
- No automated UI/gesture tests were added for the new swipe/tap/drag interactions; verification was manual review plus the existing unit test suite (18 mobile tests, unaffected) and a pre-existing, unrelated 15-test failure in `FoodManager.Api.Tests` confirmed present before this change via `git stash`.
