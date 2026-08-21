# Phase 1 Data Model: Unify List Row Component

**Feature**: 010-unify-list-row-component | **Date**: 2026-08-20

**No persisted entities are added, removed, or changed by this feature.** `ShoppingItem`, `Category`, `ShoppingList`, and `CategoryCorrection` keep their exact shapes; `ShoppingListRepository`, `CategoryRepository`, `ListRepository`, and `CorrectionService` keep their exact signatures. What follows are the **UI state shapes** the new components introduce — transient, in-memory, never serialised.

## 1. `FmRowTrailing` (enum, `lib/design/list/list_row.dart`)

What occupies the row's trailing slot.

| Value | Renders | Used by |
|---|---|---|
| `grip` | `FmRowDragGrip` (6-dot glyph, 48 dp hit area) | unchecked shopping items, non-locked categories |
| `locked` | `FmRowLockedBadge` (padlock + "LOCKED") | the Uncategorised category row |
| `none` | nothing | checked/purchased shopping items |

Invariant: `trailing == grip` implies the row's drag callbacks are non-null; `locked` and `none` imply they are null. Enforced in `FmListRow.build` (a `grip` with no callbacks renders the glyph inert rather than asserting, so the component stays usable in Widgetbook/static previews).

## 2. `FmRowTitleStyle` (enum, `lib/design/list/list_row.dart`)

| Value | Typography | Transform |
|---|---|---|
| `item` | `FmTypography.itemName(density)` | none |
| `category` | `FmTypography.categoryRowName(density)` | uppercased in Dart |

## 3. `FmRowDrag` (immutable value, `lib/design/list/reorderable_row_list.dart`)

The per-row drag state the engine hands to `itemBuilder`, bundling both the visual state and the gesture callbacks so a page forwards one object rather than eight props.

| Field | Type | Meaning |
|---|---|---|
| `lifted` | `bool` | This row is the one being dragged. |
| `liftDy` | `double` | Live vertical offset of the lifted row from its resting position (includes any auto-scroll compensation). 0 unless `lifted`. |
| `reorderActive` | `bool` | A drag is in flight somewhere in this list — selects the `FmMotion.displace` transition over `Duration.zero`. |
| `displacement` | `double` | Vertical shift for this row to open the gap: `±draggedRowHeight`, or 0. Ignored while `lifted`. |
| `onDragStart` | `GestureLongPressStartCallback?` | Null when `!canDrag(index)`. |
| `onDragUpdate` | `GestureLongPressMoveUpdateCallback?` | " |
| `onDragEnd` | `GestureLongPressEndCallback?` | " |
| `onDragCancel` | `VoidCallback?` | " |

`FmRowDrag.disabled` is a `const` instance (all flags false, all callbacks null) used for rows that never participate — the page passes it straight through for headers/notices.

State transitions:

```text
idle ──long-press on canDrag row──▶ dragging(origin, rowHeight, pointerY)
dragging ──pointer move──▶ dragging(target = hitTest(pointerY) filtered by canDropAt)
dragging ──pointer within edge band──▶ dragging + autoScrolling
dragging ──release, target != null && target != origin──▶ onReorder(origin, target) ──▶ idle
dragging ──release, target == null || target == origin──▶ idle   (no callback; row animates home)
dragging ──long-press cancel | didChangeMetrics | dispose──▶ idle (no callback)
```

## 4. `_DragSession` (private mutable state inside `_FmReorderableRowListState`)

| Field | Type | Notes |
|---|---|---|
| `originIndex` | `int` | Flat index the drag started from. |
| `rowHeight` | `double` | Measured once at press, from the dragged row's own `RenderBox` — the prototype's `reorder.rowH`, and the magnitude of every sibling displacement. |
| `pointerGlobalY` | `double` | Latest global pointer Y, updated on every long-press move and every auto-scroll tick. |
| `targetIndex` | `int?` | Latest candidate drop index; `null` means "not over a valid drop position". |
| `liftDy` | `double` | Derived, not stored independently: `pointerGlobalY - pressGlobalY + accumulatedScrollDelta`. |
| `accumulatedScrollDelta` | `double` | Sum of auto-scroll jumps since press, so the lifted row tracks the finger while the list moves. |

Only one session can exist at a time; a second long-press while a session is live is ignored.

## 5. Row-geometry registry

`Map<int, GlobalKey>` on `_FmReorderableRowListState`, written by `itemBuilder` as rows are built and read during drop resolution. Entries for rows no longer mounted are skipped (their `currentContext` is null) and pruned lazily. This is the only thing that makes drop resolution independent of row height uniformity (research R1).

## 6. Page-level state deltas

| Page | Removed | Added |
|---|---|---|
| `ShoppingListPage` | `String? _draggingItemId` | none — lifted state comes from `FmRowDrag` |
| `CategoryManagementPage` | `String? _draggingCategoryId` | none |

Both pages keep their existing `_Row` sealed hierarchy / `_categories` list, `_pendingSingleTaps` tap-disambiguation timers, toast/undo state, and all repository calls unchanged.
