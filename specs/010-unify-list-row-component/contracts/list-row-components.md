# Contract: Design-System List Row Components

**Feature**: 010-unify-list-row-component | **Date**: 2026-08-20

These are the public widget APIs this feature adds to `lib/design/` and exports from `design.dart`. They are the "external interface" of a Flutter UI feature: the surface `lib/pages/` binds against. Implementers MUST match these signatures; deviations require updating this file first.

---

## 1. `FmListRow` — `lib/design/list/list_row.dart`

Supersedes `FmItemRow` (same file, renamed via `git mv` from `item_row.dart`). Renders **every** row on both screens.

```dart
class FmListRow extends StatelessWidget {
  const FmListRow({
    required this.title,
    this.titleStyle = FmRowTitleStyle.item,
    this.qty,
    this.note,
    this.showCheckbox = false,
    this.checked = false,
    this.struck = false,
    this.trailing = FmRowTrailing.none,
    this.density = FmDensity.large,
    this.onToggle,
    this.onTitleTap,
    this.onTitleDoubleTap,
    this.drag = FmRowDrag.disabled,
    super.key,
  });

  final String title;
  final FmRowTitleStyle titleStyle;
  final String? qty;                    // combined quantity + unit, e.g. "2 L"
  final String? note;
  final bool showCheckbox;
  final bool checked;                   // purchased: dims + strikes + hides grip + blocks drag
  final bool struck;                    // single-tap strike-through, independent of `checked`
  final FmRowTrailing trailing;
  final FmDensity density;
  final ValueChanged<bool>? onToggle;   // null => checkbox has no tap handler
  final VoidCallback? onTitleTap;
  final VoidCallback? onTitleDoubleTap;
  final FmRowDrag drag;
}

enum FmRowTitleStyle { item, category }
enum FmRowTrailing { grip, locked, none }
```

**Behavioural contract**

| # | Given | Then |
|---|---|---|
| L-1 | `showCheckbox: false` | no checkbox is rendered and the title occupies the leading edge |
| L-2 | `showCheckbox: true` | the checkbox reserves a real `FmSpacing.tapTargetMinAndroid` square layout footprint (a `SizedBox`, not an `OverflowBox`), with the smaller `FmSpacing.itemRow[density].checkboxSize` visual glyph centred inside via `Center` — this makes the full 48dp area hit-testable, since `RenderBox.hitTest` bounds itself to a widget's own reported size before ever calling `hitTestChildren`, so an `OverflowBox` nested in a smaller `SizedBox` paints a larger area without any of it being hit-testable |
| L-3 | `trailing: grip` | `FmRowDragGrip` renders at `sz.gripSize` inside the same real `FmSpacing.tapTargetMinAndroid` footprint (a `SizedBox` + `Center`, not an `OverflowBox`), for the same hit-testability reason as L-2 |
| L-4 | `trailing: locked` | `FmRowLockedBadge` renders; **no** grip; drag callbacks are ignored |
| L-5 | `checked: true` | name struck through in `FmColors.green` (2 px), qty/note dimmed, left border transparent, **grip suppressed and drag disabled regardless of `trailing`/`drag`** |
| L-6 | `struck: true, checked: false` | name struck through, colours stay the unchecked palette |
| L-7 | `titleStyle: category` | title uppercased and styled with `FmTypography.categoryRowName(density)` |
| L-8 | `drag.lifted: true` | background `FmColors.border`, `FmShadow.rowLifted`, transform = translate(`drag.liftDy`) × scale(`FmDrag.liftScale`), `AnimatedContainer.duration == Duration.zero`, grip tinted active |
| L-9 | `drag.reorderActive && !lifted` | transform = translate(`drag.displacement`), duration `FmMotion.displace`, curve `FmMotion.displaceCurve` |
| L-10 | long-press inside the checkbox's hit area | `drag.onDragStart` is **not** invoked (FR-006) |
| L-11 | long-press on title/qty/note/grip, row draggable | `drag.onDragStart` → `onDragUpdate` → `onDragEnd` fire in order |
| L-12 | `onTitleTap`/`onTitleDoubleTap` supplied | tap and double-tap on the title region invoke them and do **not** toggle the checkbox |
| L-13 | any configuration | every colour/size used resolves to a `lib/design/tokens/` constant (spec 008 FR-002) |

**Also exported from this file**: `FmRowDragGrip({required double size, bool active})` and `FmRowLockedBadge()`. Both are public (not underscore-private) so widget tests can assert on them directly, following the existing `ItemRowDragGrip` precedent. `FmRowDragGrip` is hidden from the `design.dart` barrel (it is an internal part, like today); `FmRowLockedBadge` is exported (the category page needs it conceptually, though it is supplied via `trailing`).

---

## 2. `FmReorderableRowList` — `lib/design/list/reorderable_row_list.dart`

The long-press + pan reorder engine. Replaces `ReorderableListView` on both pages.

```dart
class FmReorderableRowList extends StatefulWidget {
  const FmReorderableRowList({
    required this.itemCount,
    required this.itemBuilder,
    required this.onReorder,
    this.canDrag,
    this.canDropAt,          // defaults to canDrag
    this.onDragStarted,      // e.g. HapticFeedback.lightImpact()
    this.padding,
    super.key,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, FmRowDrag drag) itemBuilder;
  final void Function(int oldIndex, int newIndex) onReorder;
  final bool Function(int index)? canDrag;     // null => every row draggable
  final bool Function(int index)? canDropAt;
  final ValueChanged<int>? onDragStarted;
  final EdgeInsets? padding;
}
```

```dart
class FmRowDrag {
  const FmRowDrag({ /* lifted, liftDy, reorderActive, displacement, 4 callbacks */ });
  static const FmRowDrag disabled = FmRowDrag(/* all false/0/null */);
}
```

**Behavioural contract**

| # | Given | Then |
|---|---|---|
| C-1 | a completed drag from flat index `i` to flat index `j` | `onReorder(i, j)` fires with **`ReorderableListView` index semantics** — `newIndex` counted against the pre-removal list, identical to what `ReorderableListView.onReorderItem` would have passed. *This is the contract that keeps both pages' existing `_handleReorder` untouched; pin it with a test before writing the engine.* |
| C-2 | `canDrag(index)` is false | long-press on that row starts nothing; `itemBuilder` receives `FmRowDrag.disabled` for it |
| C-3 | pointer over a row where `canDropAt` is false at release | **no** `onReorder`; the lifted row returns to its original position (FR-012) |
| C-4 | release at the origin index | no `onReorder` (no-op drag) |
| C-5 | a drag is in flight | every row with `canDrag(index) == true` strictly between origin and target receives `displacement == ±draggedRowHeight`; rows failing `canDrag` receive `displacement == 0` (headers never shift) |
| C-6 | pointer within `FmDrag.autoScrollEdge` of the viewport top/bottom, scroll extent remaining | the list scrolls continuously toward that edge, velocity ramping to `FmDrag.autoScrollMaxVelocity`, and the drop target keeps re-resolving against the new geometry (FR-011) |
| C-7 | scroll extent exhausted, or pointer leaves the edge band, or drag ends | auto-scroll stops |
| C-8 | `didChangeMetrics` fires mid-drag (rotation/resize) | the drag is cancelled: ticker stopped, state cleared, **no** `onReorder` (FR-013) |
| C-9 | the widget is disposed mid-drag | same teardown as C-8; no exception, no leaked ticker |
| C-10 | rows of differing heights (headers vs items) | drop resolution stays correct — it hit-tests real `RenderBox` bounds, not a uniform row height |
| C-11 | `onDragStarted` supplied | invoked once per drag with the origin index, at lift |

---

## 3. `design.dart` barrel

```dart
export 'list/category_header.dart';
export 'list/list_row.dart' hide FmRowDragGrip;
export 'list/reorderable_row_list.dart';
```

The library-level doc comment's status line changes from "Not yet consumed by `lib/pages/`" to record that `ShoppingListPage` and `CategoryManagementPage` now consume it, and that `FmListRow` intentionally merges the design project's separate `lists/ItemRow` and `lists/CategoryRow` entries per this spec's FR-010.

---

## 4. Page-side binding contract

Neither page may reimplement row visuals. After migration:

- `ShoppingListPage._buildRowWidget` returns `FmCategoryHeader`, `FmListRow`, or a plain notice/spacer widget — nothing else.
- `ShoppingListPage._handleReorder` and `_applyReorder` are **byte-for-byte unchanged**. Any diff to them is a contract violation and means C-1 was not honoured.
- `CategoryManagementPage._handleReorder` keeps its locked clamp unchanged.
- Both pages keep their `Dismissible` wrappers, with `FmColors.green` / `FmColors.red` backgrounds.
- Neither page retains a `_dragProxyDecorator`, a `_dragging*Id` field, or any `AppColors` reference inside the list body.
