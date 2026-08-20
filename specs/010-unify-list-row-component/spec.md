# Feature Specification: Unify List Row Component

**Feature Branch**: `worktree-unify-list-row-component`

**Created**: 2026-08-20

**Status**: Draft

**Input**: User description: "Extract a single, configurable row component into the design system (lib/design/list/, spec 008 lineage) — optional checkbox, optional locked badge, always a drag handle when reorder is enabled — and wire both ShoppingListPage and CategoryManagementPage onto it, retiring their separate legacy inline row code. The new component adopts the ground-truth prototype's own long-press+pan drag engine (replacing ReorderableListView's delayed-drag-start mechanism on both pages) with per-row displacement, matching Food Manager.dc.html's real drag behavior. The checkbox keeps its existing 48dp OverflowBox tap target (already solved in FmItemRow) without changing its visual size. Swipe-to-delete/swipe-to-check stays as a separate outer Dismissible, untouched by the drag-engine rewrite. CategoryManagementPage gains a real AppBar (title, automatic back button) matching the rest of the app; the existing 'DOUBLE-TAP TO EDIT' hint moves to a small banner below the AppBar rather than doubling as the nav bar."

## Clarifications

### Session 2026-08-20

- Q: Does the shared row component also render the shopping list's checked/purchased-items row (currently a separate, simpler widget with no drag handle and only swipe-to-delete)? → A: Yes — the checked/purchased row is retired in favor of the shared component configured with a checkbox and no drag handle.
- Q: At the smallest list-density setting, a row's height can be under the 48dp touch-target minimum — should the drag handle's touch target overflow into surrounding space like the checkbox's already does? → A: Yes — the drag handle's touch target overflows to guarantee 48dp at every density, matching the checkbox's existing behavior.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Reliable drag-to-reorder on both list screens (Priority: P1)

A user reordering their shopping list items or their categories touches the drag handle and drags the row to a new position. The gesture is easy to start (the touch target is comfortably large), and the row lifts, follows the finger, and settles into place the same way on both screens.

**Why this priority**: This is the core complaint driving the feature — the current category-reorder drag handle is too small to reliably grab, and the two screens' drag mechanics feel inconsistent with each other and with the app's actual designed behavior.

**Independent Test**: On the category management screen, long-press-drag a category's handle to a new position; the reorder commits and persists. Repeat on the shopping list screen for an item; confirm both screens' lift/drag/drop feel and timing match.

**Acceptance Scenarios**:

1. **Given** the category management screen with 2+ categories, **When** the user long-presses and drags a category's drag handle, **Then** the row lifts, tracks the drag, and drops into the new position, and the new order persists after leaving and returning to the screen.
2. **Given** the shopping list screen with multiple items in a category, **When** the user long-presses and drags an item's drag handle within that category, **Then** the item reorders within the category and the new order persists.
3. **Given** the shopping list screen, **When** the user drags an item into a different category's section and drops it there, **Then** the item moves to that category (matching today's recategorize-by-drag behavior) and the correction is recorded for future auto-categorization.
4. **Given** the locked "Uncategorised" category row, **When** the user attempts to drag it, **Then** nothing happens — the row shows its locked indicator instead of a drag handle and does not move.
5. **Given** a list long enough to scroll, **When** the user drags a row near the top or bottom edge of the visible list, **Then** the list auto-scrolls so the row can be dropped in a position currently off-screen.

---

### User Story 2 - Easier checkbox tapping on the shopping list (Priority: P2)

A user checking off a shopping list item taps the checkbox. The tap registers reliably even if the touch isn't pixel-perfect on the small visual box, and the checkbox itself doesn't change size or shift the row layout.

**Why this priority**: Directly requested UX fix; independently valuable and independently testable from the drag work, though it ships through the same shared row component.

**Independent Test**: On the shopping list screen, tap near (not precisely on) an item's checkbox glyph; confirm it toggles checked/unchecked, and confirm the checkbox's rendered size is unchanged before and after.

**Acceptance Scenarios**:

1. **Given** an unchecked shopping list item, **When** the user taps within the checkbox's touch area (not just its visible border), **Then** the item becomes checked and its visual checkbox size is unchanged.
2. **Given** a checked shopping list item, **When** the user taps its checkbox, **Then** the item becomes unchecked.

---

### User Story 3 - Standard navigation on the category management screen (Priority: P3)

A user opens category management from the shopping list screen's menu and sees a standard top navigation bar with a title and a back control, consistent with every other screen in the app, instead of the current custom header.

**Why this priority**: Lower complexity than the drag/checkbox work and less frequently disruptive, but still an explicit, named request and a quick win once the row component work is underway.

**Independent Test**: Open category management; confirm a top app bar with a title and back button is present and behaves like other screens' back navigation; confirm the "double-tap to edit" hint is still visible somewhere on the screen.

**Acceptance Scenarios**:

1. **Given** the shopping list screen, **When** the user opens "Manage categories", **Then** the category management screen shows a top navigation bar with a title and a back control that returns to the shopping list screen.
2. **Given** the category management screen, **When** it first loads, **Then** the "double-tap to edit" hint is visible below the navigation bar.

---

### Edge Cases

- Dragging a row and releasing it outside any valid drop zone (e.g. over the checked-items section header, or off the bottom of the list) MUST leave the row in its original position — never dropped somewhere invalid or lost.
- Starting a long-press drag on the checkbox itself MUST NOT start a drag — the checkbox's own tap-to-toggle gesture takes priority in that zone.
- A swipe-to-delete gesture started elsewhere on the row MUST NOT be interpreted as the start of a drag, and vice versa.
- Dragging a category to before the locked "Uncategorised" row MUST clamp the drop position so "Uncategorised" always stays last.
- Rotating the device or resizing the window mid-drag MUST cancel the in-progress drag cleanly rather than leaving a row stuck in a lifted state.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The category management screen MUST display a standard top navigation bar with a page title and a back control, matching the navigation pattern used elsewhere in the app.
- **FR-002**: The "double-tap to edit" hint currently shown at the top of the category management screen MUST remain visible to users, relocated to a banner below the navigation bar rather than serving as the screen's header.
- **FR-003**: The shopping list screen and the category management screen MUST use the same drag-to-reorder mechanics (long-press to lift, drag to reposition, release to drop) so the behavior is indistinguishable between the two screens.
- **FR-004**: The drag handle's touch-activatable area MUST meet or exceed the platform's minimum recommended touch target size (48dp) on both screens at every list-density setting, regardless of the drag handle glyph's visual size — overflowing into surrounding row space where the row's own height is smaller than 48dp, the same way the checkbox's touch target already does.
- **FR-005**: The shopping list checkbox's touch-activatable area MUST meet or exceed the platform's minimum recommended touch target size (48dp), and tapping it MUST NOT change the checkbox's rendered visual size.
- **FR-006**: Reordering (dragging) a row MUST NOT be triggerable from the checkbox's touch area, and toggling the checkbox MUST NOT be triggerable from the drag handle's touch area.
- **FR-007**: Swipe-to-delete (both screens) and swipe-to-check (shopping list screen) MUST continue to function unchanged, independent of the drag-to-reorder gesture.
- **FR-008**: Dragging a shopping list item into a different category's section MUST move it into that category and MUST continue to record a correction for future auto-categorization, matching current behavior.
- **FR-009**: The locked "Uncategorised" category row MUST NOT show a drag handle and MUST NOT be reorderable; it always remains last.
- **FR-010**: All rows on both screens — including the shopping list's checked/purchased-items section — MUST be rendered by one shared, configurable row component (supporting an optional checkbox, an optional locked indicator in place of the drag handle, and a drag handle only when reordering is enabled for that row) rather than by separate per-screen or per-section row-building code.
- **FR-011**: Dragging a row near the top or bottom edge of a scrollable list MUST auto-scroll the list so off-screen drop targets remain reachable.
- **FR-012**: A drag that is released outside any valid drop position MUST leave the dragged row in its original position.
- **FR-013**: An in-progress drag MUST be cancelled cleanly (row returns to its original position, no error) if the drag is interrupted, e.g. by a screen size change.

### Key Entities

- **List Row Component**: The shared, configurable visual+gesture unit used by both screens. Configuration includes whether a checkbox is shown, whether the row is locked (shows a locked indicator instead of a drag handle), and whether reordering is enabled. Not a persisted data entity — a UI building block.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Users can successfully start a drag-to-reorder on the first attempt (no missed-touch retries) at least as reliably on the category management screen as on the shopping list screen, measured by matching touch-target sizes across both screens.
- **SC-002**: Checkbox mis-taps (taps that land within the intended touch area but don't register) drop to zero in manual testing across all list density settings.
- **SC-003**: The category management screen's navigation (title + back control) is visually and behaviorally indistinguishable from other screens' navigation bars in a side-by-side review.
- **SC-004**: All existing shopping-list and category-management behaviors that depend on drag, swipe, or checkbox interaction (recategorize-by-drag, swipe-to-delete, swipe-to-check, locked-row protection) continue to pass their existing test coverage after the row component is unified.

## Assumptions

- The category management screen has no grouping/sections (unlike the shopping list's per-category groups), so "drag near an edge auto-scrolls" and "locked row stays last" are the only cross-position constraints needed there.
- List density (the existing "List item size" setting) continues to be respected by the shared row component exactly as it is today for both screens.
- No new persisted data or settings are introduced by this feature — it is a UI/interaction consolidation only.
- The shared row component becomes part of the spec 008 design-system library (`lib/design/list/`) and is exported from `design.dart`, but bringing the rest of spec 008's still-unfinished component catalog to completion is out of scope here.
- Visual styling (colors, spacing, borders, lifted/dragging appearance) for both screens comes from the existing design tokens (`FmColors`/`FmSpacing`/etc.), superseding the legacy `AppColors`-based styling currently used by both pages' row code.
