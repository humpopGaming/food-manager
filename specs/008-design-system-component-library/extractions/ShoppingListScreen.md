# Extraction Spec: Shopping List screen

**Status**: Draft — presented for owner approval per FR-005b/FR-005a. Covers the screen-level
anatomy NOT already covered by `ItemRow.md` (row anatomy/gestures/drag) or `CategoryHeader`
(covered inline in `list/category_header.dart`'s own header comment, reused as-is here): the
progress bar, empty/all-done states, the collapsible checked-items section + auto-delete
notice, and the add-item bar.

**Source read**: `Food Manager.dc.html` — the `<!-- PROGRESS -->` block, the shopping-list
screen's `isEmpty`/`allDone`/`hasChecked`/`showChecked` blocks, the `toggleShowChecked` row, and
the `<!-- ADD BAR -->` block, plus their state in `enrich()`/the top-level `render()` state
object (`progressStyle`, `checkedVerb`, `chevronStyle`, `newItemQty`, `onQtyInc`/`onQtyDec`,
`addBtnStyle`). Read 2026-08-15. `components/core/Chip.jsx`/`PillButton.jsx` were checked per
this piece's brief but are NOT used by anything built here — see §4.

---

## 1. Progress bar

`height:3px` track (`background:#1e2329`, i.e. `colors.surfaceCard`), fill `background:#1FD07A`
(`colors.green`) sized to `${checkedCount/totalCount * 100}%`, `transition:'width .25s ease'`.

**Correction to the pre-migration page**: `shopping_list_page.dart`'s inline `_progressBar()`
animated over 350ms/`Curves.easeOut` and used `AppColors.borderStrong` for the track. Neither
matches the prototype (250ms/`ease`, `#1e2329`/`surfaceCard`). `FmShoppingProgressBar` corrects
both. New tokens: `FmMotion.progressBar`/`progressBarCurve`, `FmSpacing.progressBarHeight`.

Built as `FmShoppingProgressBar(progress: double)`.

## 2. Empty vs. all-done — confirmed DISTINCT, not the same state re-skinned

Two separate `sc-if` blocks with different trigger conditions, copy, and sizes:

- **`isEmpty`** (`total === 0`, i.e. the list has zero items period): "Nothing to grab." — 40px
  bold hero, centered both axes, `padding:'0 32px 80px'`. Built as `FmShoppingEmptyState`.
- **`allDone`** (`total > 0 && activeCount === 0`, i.e. the list has items but every one is
  checked): "Everything's grabbed." — 14px muted, centered horizontally only, inline in the list
  flow (not a full-screen takeover), `padding:'28px 16px 20px'`. Built as `FmAllDoneNotice`.

These render in mutually exclusive states in the prototype's own state machine (`isEmpty` implies
`allDone` is false, since `allDone` requires `total > 0`), and the pre-migration page already
modeled them as two separate flags (`_isListEmpty` vs. `_allGrabbed`) — this extraction confirms
that split was correct, it isn't inventing a distinction.

**Flagged, not ported**: the prototype's "Nothing to grab." title has an absolutely-positioned
green underline stripe under the final period, sized to that glyph's own rendered width — no
Flutter API measures per-glyph width without a manual `TextPainter` pass. Ported as the
pre-migration page's own simplification: the period rendered solid green instead. See
`shopping_empty_state.dart`'s header.

## 3. Checked-items section

- **Header** (`toggleShowChecked` row): `padding:16px`, `background:#0d1013`
  (`colors.canvasAlt`), 1px `borderSubtle` top+bottom, centered `"($count) Show/Hide checked
  items"` + chevron (`M6 9l6 6 6-6`, `rotate(180deg)` when expanded, `transition:transform .2s
  ease`). Built as `FmCheckedSectionHeader(count, expanded, onTap)` — the caller (the page) owns
  the actual expand/collapse boolean, same convention as every other stateless toggle in this
  library.
- **Auto-delete notice** (shown only while expanded, above the checked rows): static copy "All
  checked items are auto deleted", `12px`/`colors.textFaint`, `padding:'10px 16px 12px'`, 1px
  `borderSubtle` bottom. Built as `FmAutoDeleteNotice`. The prototype's copy is a *static* string
  with no interpolated duration — the actual configured duration
  (`AutoDeleteMinutes`/`selectedDeleteLabel`) lives entirely in Settings (a separate
  `openCheckedSheet` sheet, out of this screen's scope, untouched here).
- **Checked item rows**: reuse `FmItemRow` with `checked: true` (grip auto-hidden, name struck
  green per `ItemRow.md` — no new component needed).

New tokens: `FmMotion.checkedChevron`/`checkedChevronCurve`, `FmSpacing.checkedSectionPad`/`Gap`,
`checkedNoticePadTop`/`PadX`/`PadBottom`. New typography: `FmTypography.checkedSectionLabel`/
`checkedNotice`.

## 4. Add-item bar

`<!-- ADD BAR -->` block: `height:72px`, `padding:'10px 13px'`, `gap:10px`, three children —
name field (`flex:1`), quantity field (fixed `96px`), submit button (`52x52`).

- **Name field**: identical shape/label convention to `FmAddListBar`'s field (`52px` height,
  `10px` radius, floating "Name"/hint-text label) — same token reuse
  (`FmSpacing.addBarFieldHeight/Radius/Gap`, `FmTypography.addBarLabel/Input`).
- **Quantity field — confirmed present, contra the task inventory's phrasing**: `qtyFieldStyle`
  (`width:96px`, same height/radius, `opacity: newItem.trim() ? 1 : 0.5`), floating "Quantity"
  label, mono/tabular `20px`/`w700` centered input (`newItemQty`, default `'1'`), and a 30px-wide
  column of two mini stepper buttons (`onQtyInc`/`onQtyDec`, up/down caret glyphs,
  `disabled: qtyDisabled` mirrors the field's own enabled state). Built into `FmAddItemBar`
  directly (not a separate reusable stepper component — nothing else in this screen or the
  inventoried pieces needs a standalone stepper yet, YAGNI).
- **Unit chips — confirmed ABSENT from the add bar.** The task inventory for this piece said
  "add-item bar with quantity steppers and unit chips." Reading the prototype's actual ADD BAR
  markup: it has a quantity stepper (see above) but no unit-chip row at all. `unitChips`
  (`['L','kg','mL','g']`, from `components/core/Chip.jsx`'s pattern) exists ONLY on the separate
  `EditItemSheet` (opened by double-tapping a row; `lib/widgets/edit_item_sheet.dart`, a
  pre-existing widget not yet part of `lib/design/`, out of scope for this piece). **Not built
  here** — flagged rather than invented, per this project's own ground-truth-over-inventory rule.
  No `FmChip` component was created as a result (nothing in this piece needs one yet).
- **Submit button**: `addBtnStyle` — `52x52`, `borderRadius:'10px'`, `background: newItem.trim()
  ? green : #2B3139`, `transition:'background .12s ease'` (already `FmMotion.addButtonBg` from
  `FmAddListBar`'s own trace). **Correction to the pre-migration page**: it used a fully round
  pill (`BorderRadius.circular(9999)`) — corrected to the prototype's actual `10px` radius.

**Scope note — this is the one non-presentational change in this piece.** The pre-migration
`_commitAddItem` never captured a quantity at add time (`ShoppingItem` was always created with
`quantity: null`); the prototype's `addItem()` always submits `newItemQty` (default `'1'`)
alongside the name. `FmAddItemBar.onSubmit` now hands the page a quantity, and the page passes it
into the created `ShoppingItem`. This is additive only — `ShoppingItem.quantity` and
`ShoppingListRepository.add()` already supported this field; nothing in `lib/services` changed,
per FR-010's "repositories/services untouched."

## 5. Cross-category drag — correction to `ItemRow.md`

`ItemRow.md` §4 concluded cross-category drag-and-drop was "confirmed absent from the prototype,"
searching for `overCat`/`dropTarget`/`targetCategory`/`dragCat`/`crossCategory`/`recateg*`. A
closer read of the same file's actual drag engine (`rowDown`/`rowMove`/`_findDropTarget`/`rowUp`)
finds cross-category drag **is** implemented: `_findDropTarget` computes a `targetCat` from the
pointer's hover position across category boundaries (not just an in-category index),
`rowUp` calls `this._moveToCategory(l.items, r.id, r.cat, r.targetIndex)` whenever `r.cat !==
r.startCat`, and each category group additionally renders a `showEmptyZone` ("Drop here",
`reorderActive && items.length === 0`) dashed placeholder so a category that's mid-drag emptied
of its last item doesn't disappear from the list. None of these identifiers were in the prior
search's keyword list, which is presumably why they were missed.

This matters because the **already-shipped** `lib/pages/shopping_list_page.dart` independently
implements the same behavior via `_handleReorder`/`_applyReorder` (reassigns `dragged.categoryId`
when dropped under a different category header, records a `CategoryCorrection`). So there is no
"new scope" decision to make here — cross-category drag is both ground-truth-backed AND already
shipping; this piece preserves it exactly (see §6 below), it does not need to be built.

**Not ported** (flagged, small, well-scoped follow-up): the "Drop here" empty-zone placeholder
for a category that becomes empty mid-drag. The current page's `_groupedItems()` filters
zero-item categories out entirely regardless of drag state, so a category that's dragged empty
simply vanishes mid-gesture rather than showing a placeholder. Reproducing this needs plumbing a
"some drag is active" flag into `_groupedItems()`'s filter and a new small `FmDropHere`-style
placeholder widget — deliberately left out of this pass to keep the (already large) scope
bounded; flagged explicitly rather than silently added or silently dropped.

## 6. Drag/swipe mechanics — preserved exactly, not rebuilt

Per this piece's explicit instruction, the shipped `ReorderableListView` +
`ReorderableDelayedDragStartListener` drag (press-and-hold lift, settle animation,
cross-category re-categorization) and the shipped `Dismissible`-based swipe-to-check/delete are
UNCHANGED — only their visual row is now `FmItemRow` instead of the page's inline row. See
`item_row.dart`'s 2026-08-15 header addendum for how `FmItemRow` was extended (`wrapGrip`,
`onNameTap`/`onNameDoubleTap`, `struck`) specifically so those exact mechanics could keep driving
it, rather than the row's own (differently-modeled) `onDragStart`/`onDragUpdate`/`onDragEnd`
drag contract, which nothing in the real app actually uses.
