# Phase 0 Research: Shopping-List Interaction Fixes

All product decisions for this feature were already resolved in the 2026-09-10 grilling
session (see spec.md Clarifications and
[../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md) §015) — there are no
`NEEDS CLARIFICATION` markers left in the Technical Context. This document covers the
remaining **implementation-approach** research: how to build each fix within the
existing architecture.

## 1. Category-order stale-state fix (US1 / FR-001)

**Decision**: `shopping_list_page.dart` re-reads `widget.list.categoryOrder` (via
`orderCategoriesForList`) whenever the page becomes visible again after a route that could
have changed it, not only in the one-time `_load()` on `initState`. Concretely: re-run the
category-order (and category set) portion of `_load()` in `didPopNext` (requires a
`RouteAware`/`RouteObserver`, already a common Flutter pattern) — or, more simply, re-run
it in a `Navigator.push(...).then((_) => …)` continuation specifically around the
`CategoryManagementPage` push, since that's the only route that mutates category order for
this list. The latter is less invasive and matches the codebase's existing style
(`_body()`/`_load()` are plain page-owned methods, no observers elsewhere in
`shopping_list_page.dart`).

**Rationale**: `CategoryManagementPage` already calls `setCategoryOrder(widget.list.id, …)`
on the server-of-truth JSON store; the bug is purely that the shopping-list page's
in-memory `_categories` (computed once) never re-derives from it. A push-then-reload is the
minimal fix consistent with "Repository/Service Separation" (no new service, no
state-management package) and fixes the confirmed repro (A,B,C → drag A to bottom →
back → still A,B,C) exactly.

**Alternatives considered**:
- A `ValueNotifier<List<String>>` for category order broadcast from `ListRepository`
  (mirrors spec 012's `AlexaConnectionService` pattern) — rejected as over-engineering
  (YAGNI) for a value that only ever changes from one specific child route.
- A `RouteObserver` — more general (also catches e.g. a hypothetical future route that
  changes category order) but adds an app-wide route-observation dependency for a
  single-caller problem; revisit only if a second mutator of `categoryOrder` appears.

## 2. Edit-sheet category dropdown layout (US2 / FR-002, FR-006)

**Decision**: Before implementation, produce a Flutter mock of the `[category ▾] [name]`
row (per spec.md Clarifications: "item 3's field split gets a Flutter mock first") and get
owner sign-off. The mock renders in isolation (a widgetbook use-case or a throwaway
harness) at 360dp/`textScaler` 2.0 with a long category name and a long item name to prove
the no-overflow requirement (FR-006) before the real sheet is touched.

**Rationale**: This is the one genuinely new layout in the feature — squeezing a dropdown
selector and a text field onto one row inside a sheet that already has tight vertical
budget (`FmEditItemSheet`'s existing overflow-regression history, see the file's own
header comments) — so validating it standalone is cheaper than iterating inside the full
sheet.

**Dropdown widget choice**: A `DropdownButton`/`PopupMenuButton`-style compact selector
(not a full bottom sheet) so it fits inline in the row per the owner's instruction ("split
that row into two parts"). Exact widget chosen during the mock step; must support: showing
the current category's short label, opening a scrollable list of all categories, closing
without commit, truncating long names with ellipsis rather than wrapping (row is one line).

**Alternatives considered**: A full-screen or bottom-sheet category picker launched by
tapping the field (like the existing `FmEditCategorySheet` pattern) — rejected because the
owner was explicit the picker is a **dropdown on the same row**, not a second sheet.

## 3. Correction recording on category change (US2 / FR-005)

**Decision**: Reuse `CorrectionService.record` exactly as `shopping_list_page.dart`'s
`_applyReorder` already does (lines ~502-507) — same `CategoryCorrection` shape
(`itemName`, `originalCategoryId`, `correctedCategoryId`, UTC timestamp) — called from the
edit-sheet's `onDone` handler only when `result.categoryId != item.categoryId`.

**Rationale**: Spec FR-005 requires parity with the existing drag-to-recategorise
correction path; no new correction semantics, so no new service method needed — the
existing `record()` call is sufficient, just from a second call site.

## 4. Quantity field: minimum/default/coercion (US3 / FR-007–FR-010)

**Decision**: `FmAddItemBar`'s internal `_qty` state (already `int`, already defaults to
1, already floors — per the component's existing doc comments) changes its floor from 0 to
**1**, and its `TextField`'s `onChanged`/`onSubmitted`/focus-loss handling coerces
non-numeric or sub-1 input back to 1 rather than to 0. The "always show quantity on the
row" requirement (FR-009) is a `shopping_list_page.dart`/row-rendering change: the existing
quantity-meta-line logic (`item.quantity == null ? null : ...`) changes to render whenever
`quantity != null` (which it now always will be, since the add path always supplies ≥ 1),
rather than only when set explicitly via the edit sheet.

**Rationale**: Reuses the existing typed stepper state machine; the only behavioural delta
is the floor value and the always-persist-a-quantity-on-add contract.

**Alternatives considered**: Making `quantity` non-nullable end-to-end — rejected;
FR-014 explicitly keeps `ShoppingItem.quantity` as-is (`double?`/`decimal?`) since
voice-added items, pre-existing items, and any future null-quantity path must keep
working; the add-bar simply always supplies a value ≥ 1 going forward.

## 5. Add bar rework to the owner's Add Bar spec (US3 / FR-011–FR-013)

**Decision**: Translate the owner's native-Android-flavoured spec (pasted 2026-09-10,
`LinearLayout`/`TextInputLayout`/Material3 XML attrs, with a Jetpack Compose fallback) into
Flutter widgets rather than porting markup:

| Spec term | Flutter equivalent |
|---|---|
| 72dp height, 13/10dp padding, 10dp gaps | `Container` height, `EdgeInsets`, gap `SizedBox`s — all as new/existing `FmSpacing` tokens |
| 1dp top hairline | `Border(top: BorderSide(...))` or a 1px `Container` above the bar, using `colors.border`/`bgHairline` token |
| `adjustResize` + IME padding | `Scaffold(resizeToAvoidBottomInset: true)` (already Flutter's default) + wrapping the bar in `Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom))`, OR placing the bar inside a `SafeArea`+`Column` bottom slot that Flutter already resizes — verified against the current `Scaffold` structure in `shopping_list_page.dart` (`body: SafeArea(child: Column(children: [... , _addItemBar()]))`), which already resizes with the keyboard; only needs confirming, not rebuilding |
| `TextInputLayout` filled style, floating hint | `TextField` with `InputDecoration(filled: true, ...)` — matches `FmAddItemBar`'s existing `_nameField` structure |
| Fixed 96×52 quantity field, centred, numeric | `SizedBox(width: 96, height: 52)` wrapping a centre-aligned `TextField(keyboardType: TextInputType.number)` |
| Overlaid stepper column, 30dp, 1dp divider | `Stack`/`Positioned` overlay on the quantity field's trailing edge, two `IconButton`/`InkWell` chevrons in a `Column`, `VerticalDivider` |
| Icon-only 52×52 add button, 10dp radius | `Material`/`InkWell` or `FilledButton.icon`-equivalent sized `SizedBox(52,52)`, `BorderRadius.circular(10)` |
| Enabled-state ColorStateList + 150ms | `AnimatedOpacity`/`AnimatedContainer` at `FmMotion`'s existing 150ms token, driven by `setState` on the name-field listener (matches the component's existing `_onUnitChanged`-style pattern in the sibling `edit_item_sheet.dart`) |
| Theme attrs, not literals | `context.fmColors` tokens throughout (already the house convention) |

**Rationale**: Every mapped primitive already has a direct Flutter equivalent used
elsewhere in `lib/design/`; no new dependency is needed. The type-stack override (normal,
not mono, for the quantity digits — owner decision, Clarifications) is a one-line style
change from the pasted spec's `jetbrains_mono` to the existing default `FmTypography` body
style.

**Alternatives considered**: None — this is a direct, unambiguous translation task per an
owner-supplied spec; no design-space exploration needed.

## 6. Wiring `FmAddItemBar` into `shopping_list_page.dart`

**Decision**: Replace the page's ad-hoc `_addController`/inline `Row` add UI (lines
~925-958 today) with `FmAddItemBar(onSubmit: (name, quantity) => _commitAddItem(name,
quantity))`, threading `quantity` through to the `ShoppingItem` constructed in
`_commitAddItem`. Existing behaviour this must preserve: duplicate-name handling
(`DuplicateItemException`), AI category suggestion + toast ("Sorted into <category>"),
and keyboard/focus retention (spec 014 P1-1, built alongside or just before this).

**Rationale**: `FmAddItemBar` already exists as the design-system component for exactly
this purpose (its own file header notes it was extracted for `shopping_list_page.dart` but
never wired in); using it directly avoids a second parallel implementation of the same
control.
