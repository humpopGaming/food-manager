# Implementation Plan: Unify List Row Component

**Branch**: `worktree-unify-list-row-component` (spec-kit feature `010-unify-list-row-component`) | **Date**: 2026-08-20 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/010-unify-list-row-component/spec.md`

> Branch-name note: this feature is developed in the git worktree `food-manager.worktrees/unify-list-row-component` on branch `worktree-unify-list-row-component`, which does not match spec-kit's `NNN-feature-name` pattern. `.specify/feature.json` points at `specs/010-unify-list-row-component`; set `SPECIFY_FEATURE=010-unify-list-row-component` before invoking any spec-kit script that validates the branch name.

## Summary

`ShoppingListPage` and `CategoryManagementPage` each hand-roll their own row widget (`_itemRow`, `_checkedItemRow`, `_categoryRow`), each styled from the legacy `AppColors`/`theme.dart` system and each reordered by `ReorderableListView` + `ReorderableDelayedDragStartListener`. This feature replaces all three with **one** design-system row (`FmListRow`, in `lib/design/list/list_row.dart` — the generalisation of today's `FmItemRow`) driven by **one** design-system reorder engine (`FmReorderableRowList`, in `lib/design/list/reorderable_row_list.dart` — a port of the prototype's `rowDown`/`rowMove`/`rowUp`/`rowCancel` long-press+pan engine), and moves both pages onto `FmColors`/`FmSpacing`/`FmTypography`/`FmMotion` tokens.

Two capabilities the prototype's engine does not have are designed here as explicit, documented Android additions: **auto-scroll near the viewport edges** (FR-011) and **cross-category drop on the shopping list** (FR-008). Both are made possible by one central decision: the engine operates on the page's **flat row index space** and resolves a drop by **geometric hit-testing the finger against the live render boxes of the currently laid-out rows**, then emits a `ReorderableListView`-compatible `(oldIndex, newIndex)` pair. That keeps `ShoppingListPage._handleReorder`/`_applyReorder` (the cross-category + `CategoryCorrection` logic) and `CategoryManagementPage._handleReorder` (the locked-row clamp) working unchanged, so the deliberate deviation from the prototype survives the engine swap for free.

`CategoryManagementPage` additionally gains a real `AppBar` (title + automatic back button) with the "DOUBLE-TAP TO EDIT" hint demoted to a banner below it. Swipe-to-delete / swipe-to-check stay exactly where they are: an outer `Dismissible` wrapping the new row, untouched by the drag work.

## Technical Context

**Language/Version**: Dart (Flutter SDK ^3.3.0)

**Primary Dependencies**: Flutter framework widgets only (`GestureDetector`, `ListView.builder`, `ScrollController`, `Ticker`, `Dismissible`, `AppBar`). **No new pub packages** — the reorder engine is written by hand precisely because `ReorderableListView` is being retired.

**Storage**: N/A — no model, repository, or persisted-shape change. `ShoppingListRepository.saveAll`, `ListRepository.setCategoryOrder`, and `CorrectionService.record` are all called exactly as they are today.

**Testing**: `flutter_test` widget tests under `src/FoodManager.Flutter/test`, mirroring `lib/`. Design-system components are tested in `test/design/list/`, pages in `test/pages/` (spec 008 convention: assert on token values, not literals).

**Target Platform**: Android (Flutter, `FoodManager_API35` AVD for manual verification)

**Project Type**: Mobile app (Flutter), single project. No server/API change.

**Performance Goals**: Drag must hold 60 fps: per-frame work during a drag is bounded to (a) one `RenderBox` bounds read per *currently laid-out* row and (b) one `setState` on the list widget. No per-frame allocation of row widgets beyond what `ListView.builder` already does. Auto-scroll runs off a single `Ticker`, not a `Timer.periodic`.

**Constraints**: Offline/local-first unaffected (pure UI change). Touch targets ≥ 48 dp for both checkbox and drag grip at every density (FR-004/FR-005) without changing rendered glyph size. Every visual value must resolve to a `lib/design/tokens/` constant (spec 008 FR-002) — no literal colors/sizes in the new component files.

**Scale/Scope**: 2 pages rewritten in their row/list regions, 1 design-system component generalised + renamed, 1 new design-system component (the reorder engine), 3 legacy row builders deleted, ~4 new/updated test files. Lists are small (tens of rows), so geometric hit-testing over laid-out rows is cheap.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First**: Pass. Pure Flutter/Dart client work; `FoodManager.Api` untouched.
- **II. Repository/Service Separation**: Pass, and improved. All drag state moves *out* of the pages (`_draggingItemId`, `_draggingCategoryId` are deleted) into a reusable widget in `lib/design/`; the pages keep only the domain callbacks they already have. No state-management package or DI framework introduced — `FmReorderableRowList` is a plain `StatefulWidget` with callback props, and `AppServices` wiring is unchanged.
- **III. Test-First (NON-NEGOTIABLE)**: Gate applies and is the backbone of `tasks.md`. Widget tests for `FmListRow`'s new configurations, for every documented behaviour of `FmReorderableRowList` (lift, displace, drop-index contract, invalid drop, locked clamp, auto-scroll, metrics-change cancel), and for both pages' post-migration behaviour MUST be written and observed failing before the corresponding implementation task.
- **IV. Local-First by Default, Opt-In Server Sync**: Pass. No network call added or removed; the cross-category drop still records its `CategoryCorrection` through the existing local `CorrectionService`.
- **V. Simplicity and YAGNI**: Pass, with one judgement call recorded below. Zero new dependencies. The hand-written engine is not gold-plating — it is mandated by FR-003 (both screens must use the prototype's mechanics) and by the fact that `ReorderableListView` cannot express the prototype's lift/displace visuals or a heterogeneous row list with per-row drop validity.

**Judgement call (not a violation, recorded for review)**: `FmReorderableRowList` and `FmListRow` are two components rather than one. A single mega-widget was rejected because the row is used *without* the engine (the checked/purchased section is non-reorderable, FR-010) and because the engine is row-agnostic (it drives categories and items alike). Two components with one seam is the smaller design, not the larger one.

No violations. Complexity Tracking table not required.

## Project Structure

### Documentation (this feature)

```text
specs/010-unify-list-row-component/
├── spec.md
├── plan.md              # This file
├── research.md          # Phase 0 output — the four hard mechanics decisions
├── data-model.md        # Phase 1 output — UI state shapes (no persisted entities)
├── quickstart.md        # Phase 1 output — how to build/run/verify
├── contracts/
│   └── list-row-components.md   # Public widget API contracts (FmListRow, FmReorderableRowList)
├── checklists/
└── tasks.md             # Phase 2 output (/speckit.tasks — NOT created here)
```

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/
│   ├── design/
│   │   ├── design.dart                       # barrel: export the new files; drop the
│   │   │                                     #   "Not yet consumed by lib/pages/" status line
│   │   ├── list/
│   │   │   ├── list_row.dart                 # NEW FILE (git-mv of item_row.dart):
│   │   │   │                                 #   FmListRow (was FmItemRow, generalised),
│   │   │   │                                 #   FmRowDragGrip (was ItemRowDragGrip, +48dp
│   │   │   │                                 #   OverflowBox), FmRowLockedBadge (moved from
│   │   │   │                                 #   category_management_page.dart), private
│   │   │   │                                 #   _Checkbox/_CheckmarkPainter/_SixDotPainter/
│   │   │   │                                 #   _PadlockPainter
│   │   │   ├── reorderable_row_list.dart     # NEW: FmReorderableRowList + FmRowDrag +
│   │   │   │                                 #   auto-scroll + drop resolution
│   │   │   ├── category_header.dart          # unchanged
│   │   │   └── item_row.dart                 # DELETED (superseded by list_row.dart)
│   │   └── tokens/
│   │       ├── spacing.dart                  # + categoryRow density values, gripTapTarget
│   │       ├── shape.dart                    # + FmDrag (auto-scroll edge/velocity, liftScale)
│   │       ├── typography.dart               # + FmTypography.categoryRowName(density)
│   │       └── colors.dart                   # unchanged (surfaceLocked/border already present)
│   └── pages/
│       ├── shopping_list_page.dart           # _itemRow/_checkedItemRow/_checkbox/_itemLabels/
│       │                                     #   _dragHandle/_categoryHeader/_dragProxyDecorator
│       │                                     #   deleted; _draggingItemId deleted;
│       │                                     #   ReorderableListView -> FmReorderableRowList;
│       │                                     #   _handleReorder/_applyReorder unchanged
│       └── category_management_page.dart     # AppBar + hint banner; _categoryRow/_LockedBadge/
│                                             #   _PadlockPainter/_dragProxyDecorator deleted;
│                                             #   _draggingCategoryId deleted
└── test/
    ├── design/list/
    │   ├── list_row_test.dart                # RENAMED+EXTENDED from item_row_test.dart
    │   ├── reorderable_row_list_test.dart    # NEW — the engine's whole contract
    │   └── category_header_test.dart         # unchanged
    └── pages/
        ├── shopping_list_page_reorder_test.dart      # NEW — within/cross-category + invalid drop
        ├── shopping_list_page_checked_row_test.dart  # NEW — checked section uses FmListRow
        └── category_management_page_test.dart        # NEW — no coverage exists today
```

**Structure Decision**: Single Flutter project. New work lands in the existing spec-008 design library (`lib/design/list/`) plus its mirrored test folder; page changes are confined to the two named files. No new top-level directory, no new package.

## Key Design Decisions

These are settled; implementers must follow them rather than re-derive. Full rationale in [research.md](research.md), exact APIs in [contracts/list-row-components.md](contracts/list-row-components.md).

### D1 — One row component: `FmListRow`, by generalising `FmItemRow`

`item_row.dart` is renamed to `list_row.dart` and `FmItemRow` to `FmListRow`; `ItemRowDragGrip` becomes `FmRowDragGrip`; the category page's `_LockedBadge`/`_PadlockPainter` move in as `FmRowLockedBadge`. Rename rather than add-a-sibling: FR-010 mandates exactly one row component, and leaving `FmItemRow` behind would leave two.

The row's shape is parameterised by three orthogonal switches, not by a "kind" enum:

- `showCheckbox` (+ `checked`, `onToggle`) — shopping rows true, category rows false.
- `trailing`: `FmRowTrailing.grip | locked | none` — grip when the row is reorderable, `locked` for Uncategorised, `none` for checked/purchased rows.
- `titleStyle`: `FmRowTitleStyle.item | category` — selects `FmTypography.itemName(density)` vs the new `FmTypography.categoryRowName(density)` (uppercase, bold, 1.2 letter-spacing). The label is uppercased in Dart for `category`, matching `FmCategoryHeader`'s existing precedent.

`struck` is added as a *separate* prop from `checked` (the shopping list's single-tap strike-through is an item state the prototype's `ItemRow` contract does not carry; it is recorded as a translation decision in the file header). `onTitleTap`/`onTitleDoubleTap` are exposed so both pages keep their tap-to-strike / double-tap-to-edit / double-tap-to-rename behaviour.

Deviation from spec 008's component inventory (which lists `lists/ItemRow` and `lists/CategoryRow` separately) is deliberate and MUST be recorded in `list_row.dart`'s header comment alongside the existing translation-decision block.

### D2 — Drag gestures: prototype semantics, plus a guaranteed 48 dp grip

The long-press gesture wraps the title/qty/note/grip region as a *sibling* of the checkbox (the structure `FmItemRow` already uses — a structural port of the prototype's `zone !== 'checkbox'` check), satisfying FR-006 with no gesture-arena ambiguity. The grip itself gains the checkbox's `OverflowBox` treatment: visual size stays `sz.gripSize`, hit area is forced to `FmSpacing.tapTargetMinAndroid` (48 dp), overflowing into row padding at small density (FR-004). Drag callbacks are absent entirely when the row is `checked`, `locked`, or reorder is disabled.

### D3 — Drop resolution by live geometry, in flat index space

At long-press start the engine records the origin index, the dragged row's measured height, and the pointer's global Y. On each update it walks its registry of `GlobalKey`s for the **currently laid-out** rows, reads each `RenderBox`'s global bounds, and finds the row containing the pointer. That index (adjusted for drag direction) is the candidate target.

This is the pivotal choice. Consequences:

- Heterogeneous rows are handled correctly — headers, notices, and the footer spacer have different heights than item rows, so the prototype's uniform-`rowH` index math (`origin + (dy/rowH).round()`) would mis-target on the shopping list. Geometry does not care.
- **Cross-category drop falls out for free**: because the index space is the page's flat `_buildRows()` list, dragging past a `_HeaderRow` yields a target index inside another category's span, and the page's existing `_handleReorder` resolves it into `{categoryId, afterItemId}` exactly as it does today under `ReorderableListView`.
- Auto-scroll composes cleanly: after a scroll jump the geometry is simply re-read next frame.

Sibling displacement still uses the prototype's `±rowH` (the dragged row's own measured height), applied only to rows the page marks reorderable, so headers never shift.

### D4 — Two predicates, not one: `canDrag` vs `canDropAt`

`canDrag(index)` — may this row start a drag? Shopping list: unpurchased item rows only. Category page: non-locked categories only.

`canDropAt(index)` — is this a legal resting place? Shopping list: item rows **and** category headers (a header means "first item of that category" — the case `_handleReorder` already handles). Category page: non-locked rows only, which delivers the "Uncategorised always last" clamp (FR-009) at the engine level, with the page's existing `lockedIndex` clamp retained as a belt-and-braces guard.

When the pointer is over a row that fails `canDropAt` (the checked-items header, the auto-delete notice, the footer spacer), the candidate target becomes `null`; releasing there fires **no** `onReorder` and the row animates home (FR-012). `canDropAt` defaults to `canDrag` so the category page passes one predicate.

### D5 — `(oldIndex, newIndex)` stays `ReorderableListView`-compatible

`onReorder` emits indices in the same convention the pages' current handlers consume — `newIndex` counted against the pre-removal list, i.e. the value `ReorderableListView` would have passed. This is the single most valuable constraint in the feature: it means `_handleReorder`/`_applyReorder` (cross-category + `CategoryCorrection`) and the category page's `_handleReorder` are **not modified at all**, so the recategorize-by-drag behaviour cannot silently regress. A dedicated widget test pins this convention (contract test C-1) before the engine is written.

### D6 — Auto-scroll: owned `ScrollController` + `Ticker`

`FmReorderableRowList` creates and owns the `ScrollController` it hands to its inner `ListView.builder` (rather than reaching for `Scrollable.of(context)`), so the engine is self-contained and directly testable. During a drag, if the pointer is within `FmDrag.autoScrollEdge` (56 dp) of the viewport's top or bottom edge, a `Ticker` (`SingleTickerProviderStateMixin`) runs; each tick advances `controller.jumpTo` by `velocity * dt`, where velocity ramps linearly 0 → `FmDrag.autoScrollMaxVelocity` (720 dp/s) with edge proximity, clamped to `min/maxScrollExtent`. The ticker stops when the pointer leaves the edge zone, when the extent is exhausted, or when the drag ends. The lifted row's `liftDy` is recomputed each tick against current geometry so it stays under the finger while the list moves beneath it.

`FmDrag.autoScrollEdge`/`autoScrollMaxVelocity`/`liftScale` are new tokens in `shape.dart`, documented as Android additions with **no prototype source** (the extraction spec for `ItemRow` explicitly confirms auto-scroll is absent from `Food Manager.dc.html`) — recorded as translation decisions, not silently invented values.

### D7 — Clean cancellation

`FmReorderableRowList` registers as a `WidgetsBindingObserver`; `didChangeMetrics` (rotation, window resize, keyboard) cancels any in-flight drag: ticker stopped, state cleared, no `onReorder` (FR-013). `onLongPressCancel` and `dispose()` route through the same `_cancelDrag()` path, so there is exactly one teardown.

### D8 — Page state simplification

`_draggingItemId` and `_draggingCategoryId` are deleted. The lifted look is no longer painted by the page from an id comparison; it is `FmListRow(lifted: drag.lifted, liftDy: drag.liftDy, ...)`, where `drag` is the `FmRowDrag` record the engine passes into `itemBuilder`. `_dragProxyDecorator` is deleted from both pages — the lifted shadow/scale now come from `FmShadow.rowLifted` and `FmDrag.liftScale` inside `FmListRow`, matching the prototype rather than approximating it per page.

`ShoppingListPage`'s `_categoryHeader` is replaced by the existing `FmCategoryHeader`, closing the last legacy-styling gap in the list body.

### D9 — Category page chrome

`Scaffold.appBar: AppBar(title: Text('Manage Categories'))` — matching the existing `'Manage categories'` popup-menu entry that navigates here (flagged by `/speckit.analyze` finding U1: the title text wasn't pinned by the spec, and an earlier draft used the mismatched 'Categories'). No explicit `leading`, so the automatic back button appears for the `MaterialPageRoute` push (FR-001). The "DOUBLE-TAP TO EDIT" text keeps its current styling but is re-homed into a slim banner `Container` directly below the `AppBar`, above the list (FR-002), restyled onto `FmColors.textMuted` / `FmColors.borderSubtle`.

### D10 — Swipe stays outside

Both pages keep their `Dismissible` as the **outer** wrapper around `FmListRow`, with the same `key`, directions, backgrounds, and `confirmDismiss`/`onDismissed` handlers. The engine never sees horizontal gestures: `Dismissible`'s horizontal drag and the row's long-press resolve in the gesture arena as they do today (FR-007, and the spec's "swipe must not be read as a drag" edge case). The only change is the swipe backgrounds moving to `FmColors.green`/`FmColors.red`.

## Complexity Tracking

> No Constitution Check violations to justify. Table intentionally empty.
