# Phase 0 Research: Unify List Row Component

**Feature**: 010-unify-list-row-component | **Date**: 2026-08-20

The spec arrived fully clarified (no `[NEEDS CLARIFICATION]` markers), so this document does not resolve open spec questions. It records the *mechanics* decisions that the spec deliberately left to design — the ones an implementer would otherwise have to invent — with the alternatives that were considered and rejected.

---

## R1 — How does the new drag engine decide where a row will land?

**Decision**: Resolve the drop target **geometrically**, every update, by hit-testing the pointer's global Y against the live `RenderBox` bounds of the rows currently laid out by the inner `ListView.builder`. The engine keeps a `Map<int, GlobalKey>` populated by `itemBuilder` and pruned as rows scroll out. Indices are the page's **flat** row indices.

**Rationale**:

- The shopping list's row list is heterogeneous (`_HeaderRow`, `_ItemRow`, `_CheckedHeaderRow`, `_CheckedNoticeRow`, `_CheckedItemRow`, `_EmptyNoticeRow`, `_FooterSpacerRow`), so no single `rowH` exists. The prototype's `origin + (dy / rowH).round()` math is only sound within a category of uniform rows — its own header comment admits this ("same limitation the source has"). Porting it verbatim would mis-target as soon as the finger crosses a header.
- Flat index space is what makes cross-category drop survive the rewrite: `ShoppingListPage._handleReorder(rows, oldIndex, newIndex)` already interprets a flat target by looking at the row above the drop slot. Feeding it geometry-derived flat indices keeps FR-008 working with **zero** changes to the recategorize + `CategoryCorrection` code path.
- Auto-scroll and geometry compose trivially: after a scroll jump, next frame's bounds are simply re-read. A dy-accumulator approach would need the scroll delta folded in by hand.
- Cost is negligible: only laid-out (visible) rows are measured, so it is O(visible rows) per frame on lists of tens of rows.

**Alternatives considered**:

- *Port the prototype's uniform-`rowH` index math verbatim.* Rejected: breaks on heterogeneous rows, and would force cross-category drop to be bolted on as a separate special case rather than falling out of the index space.
- *Keep `ReorderableListView` and only restyle the rows.* Rejected: FR-003 requires the prototype's lift/displace mechanics on both screens, which `ReorderableListView`'s overlay-proxy model cannot express (it has no per-sibling displacement animation and no per-row drop-validity predicate).
- *Use `Draggable`/`DragTarget` per row.* Rejected: one `DragTarget` per row means N hit-test subscribers and no natural sibling-displacement animation; it also fights `Dismissible` in the gesture arena.

---

## R2 — How does auto-scroll work, given the prototype has none?

**Decision**: The engine owns its `ScrollController`. During a drag, pointer-within-`FmDrag.autoScrollEdge` (56 dp) of the viewport edge starts a `Ticker`; each tick does `controller.jumpTo((offset ± velocity * dt).clamp(minScrollExtent, maxScrollExtent))` with velocity ramped linearly 0 → `FmDrag.autoScrollMaxVelocity` (720 dp/s) by edge proximity, then re-resolves the drop target and re-derives `liftDy` so the lifted row stays pinned under the finger.

**Rationale**: `Ticker` is frame-synced and vsync-driven, so scroll, drop resolution, and the lifted row's position all update in the same frame — no tearing between the row and the list beneath it. Owning the controller (rather than `Scrollable.of(context)`) makes the engine self-contained, keeps the widget testable in isolation, and removes any ordering dependency on where the page mounts it. `jumpTo` (not `animateTo`) because the ticker is already producing smooth per-frame motion; `animateTo` would fight it.

The prototype has **no** auto-scroll — confirmed in spec 008's `extractions/ItemRow.md` §4 ("none observed: no `scrollTop`/`scrollBy`/`scrollIntoView`/`IntersectionObserver` anywhere in the file"). So the edge distance and velocity are **new Android values with no ground truth**. Per spec 008's Design Source of Truth rule, they are added as named tokens (`FmDrag` in `tokens/shape.dart`) with a header comment recording that they are a mandated Android addition (FR-011) rather than a ported value, and flagged for the owner to confirm the feel on device.

**Alternatives considered**:

- *`Timer.periodic` scroll pump.* Rejected: not frame-aligned; produces visible judder against the lifted row's transform.
- *`Scrollable.of(context).position` from inside the row.* Rejected: puts scroll knowledge in the row component, which must stay presentational, and breaks the row's use outside a scroll view (e.g. widget tests, Widgetbook use-cases).
- *Reuse `EdgeDraggingAutoScroller` (Flutter's internal helper used by `ReorderableListView`).* Considered and rejected on YAGNI/simplicity grounds: it is tied to a `ScrollableState` obtained from context and expects a `Rect` provider callback; the hand-rolled ticker is ~25 lines, has no framework-internal coupling, and lets velocity/edge come from design tokens.

---

## R3 — How is "valid drop position" expressed, given the two screens disagree about it?

**Decision**: Two independent predicates on `FmReorderableRowList`:

| Predicate | Question | Shopping list | Category page |
|---|---|---|---|
| `canDrag(index)` | May this row be lifted? | unpurchased `_ItemRow` only | non-locked categories |
| `canDropAt(index)` | May a drag settle here? | `_ItemRow` **and** `_HeaderRow` | non-locked categories |

`canDropAt` defaults to `canDrag`, so the category page supplies one predicate and gets FR-009's "Uncategorised always last" clamp from the engine. A pointer over a row failing `canDropAt` yields a `null` candidate target; release with a `null` target fires no `onReorder` and the row animates home (FR-012).

**Rationale**: A single predicate cannot express the shopping list, where a category *header* is a legal target (meaning "become the first item of this category" — the case `_handleReorder`'s "row above is a header" branch already implements) but is never itself draggable. Conversely, the checked-items header, the auto-delete notice, and the footer spacer must be neither. Splitting the two questions makes the spec's edge case ("released over the checked-items section header → stays put") a one-line predicate rather than special-case code.

The page-level clamp in `CategoryManagementPage._handleReorder` (`newIndex.clamp(0, lockedIndex)`) is **retained** as a redundant guard — it is three lines, it is already tested behaviour, and it means a future engine bug cannot corrupt category order on disk.

---

## R4 — One row component or a family?

**Decision**: One — `FmListRow` — produced by generalising and renaming `FmItemRow` (file `item_row.dart` → `list_row.dart`). Configuration is three orthogonal switches (`showCheckbox`, `trailing: grip|locked|none`, `titleStyle: item|category`) plus optional `qty`/`note`/`struck` and tap callbacks. `ItemRowDragGrip` → `FmRowDragGrip`; the category page's `_LockedBadge`/`_PadlockPainter` move in as `FmRowLockedBadge`.

**Rationale**: FR-010 requires exactly one component for **all** rows on both screens including the checked/purchased section. Renaming rather than adding a sibling avoids ending the feature with two row components — which is precisely the state the feature exists to eliminate. Orthogonal switches beat a `kind` enum because the four real configurations (unchecked item, checked item, reorderable category, locked category) are combinations of independent facts, and a `kind` enum would need a new value the moment a fifth combination appears.

This **deviates** from spec 008's component inventory, which lists `lists/ItemRow` and `lists/CategoryRow` as separate design-project components. The deviation is mandated by this spec (FR-010) and MUST be recorded as a translation decision in `list_row.dart`'s header, in the same style as the existing block there.

**Alternatives considered**:

- *Keep `FmItemRow`, add `FmCategoryRow`, share private internals.* Rejected: fails FR-010 literally, and duplicates the drag-callback plumbing twice.
- *One row that takes a `Widget title` slot.* Rejected: pushes typography decisions back into the pages, which spec 008 FR-002 forbids.

---

## R5 — Where does the checked/purchased row's behaviour go?

**Decision**: `_checkedItemRow` is deleted. Checked rows are `FmListRow(checked: true, struck: true, showCheckbox: true, trailing: FmRowTrailing.none)` rendered by the same `itemBuilder`, with `canDrag`/`canDropAt` returning false for their indices, still wrapped in their delete-only `Dismissible`.

**Rationale**: FR-010 explicitly resolves this in the Clarifications section. `FmListRow` already hides the grip and disables dragging when `checked` (the prototype's `showGrip: !c` + `!item.collected` gate), so the checked row needs no new code — only the right props. The one behavioural gain is that tapping a checked row's checkbox now uses the same 48 dp target as every other row.

---

## R6 — Do the drag rewrite and the swipe gesture collide?

**Decision**: No change to swipe. `Dismissible` stays as the outer wrapper; the row's long-press detector stays inside it. Verified expectation: a horizontal drag beyond `Dismissible`'s threshold wins the arena as it does today, and a stationary press for `kLongPressTimeout` starts a drag as it does today, because a long-press gesture recogniser does not claim the arena on horizontal movement before its timeout.

**Rationale**: The current pages already run `ReorderableDelayedDragStartListener` (itself a long-press-delayed drag) inside a `Dismissible` without conflict — the arena behaviour is unchanged by swapping which widget owns the long press. FR-007 and the spec's "swipe must not be read as a drag" edge case are therefore covered by *not* changing this structure; both are pinned by page-level widget tests rather than by new code.

---

## R7 — What new tokens are needed, and are they legitimate?

| Token | Home | Source |
|---|---|---|
| `FmTypography.categoryRowName(density)` | `tokens/typography.dart` | Derived from the prototype's category-row label (uppercase, bold, 1.2 letter-spacing) — same derivation status as `FmCategoryHeader`; flag for owner confirmation. |
| `FmSpacing.categoryRow` (per-density values) | `tokens/spacing.dart` | Category rows reuse `FmSpacing.itemRow`'s padding/gap steps; only add distinct values if the prototype's `CategoryRow` differs — otherwise reuse and record that. |
| `FmDrag.autoScrollEdge`, `FmDrag.autoScrollMaxVelocity` | `tokens/shape.dart` | **No prototype source** (confirmed absent). Android addition required by FR-011; flagged. |
| `FmDrag.liftScale` | `tokens/shape.dart` | Ports the `1.03` currently hard-coded in `item_row.dart` and duplicated in both pages' `_dragProxyDecorator`. |

Everything else the migration needs already exists (`FmColors.surfaceLocked`, `FmColors.red`, `FmColors.green`, `FmSpacing.tapTargetMinAndroid`, `FmShadow.rowLifted`, `FmMotion.displace`).

---

## R8 — What does the existing test suite say about regression risk?

- `test/design/list/item_row_test.dart` (273 lines) covers `FmItemRow` thoroughly, including the checkbox-does-not-start-a-drag case. It is renamed to `list_row_test.dart` and extended; every existing assertion must keep passing under the new name/props (they are the regression net for the rename).
- `test/pages/shopping_list_page_test.dart` covers only list scoping — **no existing test exercises drag, reorder, or recategorize.** SC-004 ("continue to pass their existing test coverage") is therefore weaker than it sounds: the coverage largely does not exist yet and must be **written first** as part of this feature.
- **`CategoryManagementPage` has no test file at all.** A new `test/pages/category_management_page_test.dart` is required, covering the AppBar, the hint banner, reorder persistence, and locked-row protection.

This is the main risk finding of Phase 0 and is why `tasks.md` front-loads characterisation tests for the *current* behaviour before any row/engine code changes.
