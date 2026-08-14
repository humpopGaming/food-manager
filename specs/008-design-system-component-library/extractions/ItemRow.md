# Extraction Spec: `lists/ItemRow`

**Status**: Draft — presented for owner approval per FR-005b/FR-005a. Written *retroactively*: `FmItemRow` was already implemented (twice) before this gate existed in the spec. Nothing below has been implemented yet except where explicitly marked ✅; everything marked ❌ is a confirmed gap against what's already built.

**Source read**: `Food Manager.dc.html` (the `Component` class's `rowDown`/`rowMove`/`rowUp`/`rowCancel`, `toggle`/`toggleStrike`/`swipeCheckToggle`/`openEditItem`/`removeItem`/`add`/`showToast`, and the `enrich()` render function), `components/lists/ItemRow.{prompt.md,jsx,d.ts}`, `tokens/*.css`. Read 2026-08-09/10.

---

## 1. Anatomy & layout

Checkbox (left) → name + tabular qty (baseline row) → note (below, if present) → drag grip (right edge, hidden once checked). Row padding `13px`/`16px` (left/right, fixed) × density-driven vertical. Gap between elements is density-driven. Left border: 3px, green when unchecked/active, transparent when checked. Bottom border: 1px, `--fm-border-subtle` (`#1a1f24`). Background: flat canvas (`#0b0e11`), not a card surface. Per-density sizes (`Food Manager.dc.html`'s `ITEM_SIZES`, not `ItemRow.jsx`'s approximated `SIZES`):

| density | rowPad | gap | checkbox | checkIcon | grip | name | qty | note |
|---|---|---|---|---|---|---|---|---|
| small | 8 | 10 | 18 | 11 | 15 | 14 | 11 | 12 |
| medium | 11 | 12 | 21 | 12 | 16 | 15 | 11.5 | 12.5 |
| large | 15 | 14 | 24 | 14 | 18 | 16 | 12 | 13 |

✅ Implemented as built.

## 2. Visual states

- **Unchecked** (default) ✅
- **Checked**: strikethrough (green underline, 2px), name/qty/note dim further, grip hidden, left border transparent, checkbox tap/drag disabled ✅
- **Struck** (`item.strike`) ❌ **not implemented** — a *separate* boolean from `checked`, toggled by a single tap on the row (see §3). Name renders `#8b95a1` (not full primary, not the checked-muted `#707a8a`) with the same strikethrough decoration. A row can be struck without being checked. `FmItemRow` currently has no `struck` parameter at all.
- **Lifted** (mid drag-reorder) ✅
- **Displaced** (sibling making room during a reorder) ✅
- **Swipe-in-progress** ❌ **not implemented** — horizontal drag reveals a full-bleed color behind the row (red for delete, green for check), with the row itself translating by `dx`. See §3/§4.

## 3. Gestures

Everything below is read from `rowDown`/`rowMove`/`rowUp`/`rowCancel`. All start via `data-zone="checkbox"` vs. everything-else `zone` detection.

- **Tap on checkbox**: `toggle(id)` — flips `collected` immediately, no animation. ✅ implemented.
- **Tap elsewhere on the row (not checkbox)** — debounced single/double tap, ❌ **entirely unimplemented**:
  - First tap starts a 300ms timer. If no second tap arrives, `toggleStrike(id)` fires (see "Struck" above).
  - A second tap on the *same item* within 300ms cancels the strike timer and calls `openEditItem(item)` instead — opens the (unbuilt) `EditItemSheet`, seeded with the item split into `name`/`quantity`/`unit`.
- **Long-press outside the checkbox zone, item not checked**: after **300ms** (`_lpTimer`), enters reorder mode; fires `navigator.vibrate(14)` if available. ⚠️ **partially implemented, timing mismatch**: `FmItemRow` uses Flutter's stock `onLongPressStart`, whose default recognition window (`kLongPressTimeout`, 500ms) does not match the prototype's 300ms. Matching exactly requires a custom-duration long-press recognizer, not the stock one. Haptic feedback (❌) is not wired at all.
- **Swipe (horizontal drag beyond an 8px slop, only when `|dx| > |dy|`)** ❌ **not implemented**:
  - `dx` clamped to `[-170, 170]`.
  - Release with `dx < -95`: delete — `removeItem` animates the row out (`dx: -400`) over 190ms, then removes it and shows an undo toast (4000ms).
  - Release with `dx > 95`: `swipeCheckToggle` — animates the row out to the right (`dx: 420`, 190ms), then calls `toggle(id)` (same mutation as a checkbox tap, different animation).
  - Release inside the threshold: snaps back (`drag: null`).
  - Reveal backgrounds while dragging: red (`#f6465d`) behind the row when `dx < 0`, green (`#1FD07A`) when `dx > 0`, each `opacity: 1` only while actively dragged.

## 4. Drag & drop semantics

- **Reorder**: strictly **same-category only**. `rowDown` captures `arr = items.filter(i => i.category === item.category && !i.collected)`; `rowMove` computes `targetIndex = startIndex + round(dy / rowH)`, clamped to `[0, arr.length-1]`; `rowUp` commits via `_reorderWithinCat`, which only ever permutes positions *within* the same category array. ✅ implemented, matches exactly.
- **Cross-category drop** (item dragged into a different category, adopts it, lands where released): **none observed in prototype.** Confirmed by exhaustive search of the drag engine for `overCat`/`dropTarget`/`targetCategory`/`dragCat`/`crossCategory`/`recateg*` (zero matches) and by reading every `item.category` write site — it is assigned once on `add()` (via keyword-based `categorise(raw)`) and never reassigned inside `rowDown`/`rowMove`/`rowUp`. The only way an item changes category in this prototype is automatic AI categorization at add-time (`add()` → `categorise(raw)` → "Sorted into X" toast), never a drag gesture. **This was re-verified for this extraction, not assumed** — same conclusion as the prior investigation.
- **Auto-scroll while dragging**: none observed (no `scrollTop`/`scrollBy`/`scrollIntoView`/`IntersectionObserver` anywhere in the file).
- **Drop-target feedback**: none observed as a distinct affordance — the only "feedback" during a reorder drag is the lifted row's own shadow/scale/green-border and the sibling-displacement animation opening a gap. There is no highlighted drop line, no category-header highlight, nothing category-boundary-specific (consistent with there being no cross-category drop to give feedback for).

**Owner decision needed**: FR-005b's checklist template names "an Item dragged into a different Category adopts it, and lands exactly where released" as the example to document for this row. Confirmed absent from the prototype. Either (a) this stays out of scope — `ItemRow`'s drag matches the shipped app exactly (same-category only), or (b) it's new functionality to design from scratch (no ground truth exists for the interaction: what a valid drop zone looks like, whether it's the category header or any row in the target group, whether it inserts at drop position or appends). Please confirm which before any further drag work.

## 5. Data behavior

- Items are grouped by `item.category` (a category id); `groups` = `getOrderedCategories(list)` mapped to `{ items: activeItemsInThatCategory }`, filtered to categories with ≥1 *active* (unchecked) item.
- `list.categoryOrder` (per-list array of category ids) drives group order; `Uncategorised` (`id: 'uncat'`) is a fixed, always-present, locked catch-all seeded last by `defaultCategories()`.
- New items are auto-categorized on add via a keyword-matching function (`categorise(raw)`) against the item's typed name — not part of `ItemRow` itself, but the origin of the category an `ItemRow` renders under. Falls back to `'pantry'` if nothing matches.
- Mutations an `ItemRow` interaction can cause: `collected` toggle (checkbox tap, swipe-right, or... nothing else), `strike` toggle (single tap, ❌ unimplemented), position within category (drag reorder, ✅), removal (swipe-left, ❌ unimplemented), name/qty edit (via the sheet opened by double-tap, ❌ unimplemented — sheet itself doesn't exist yet either).

## 6. Motion

| interaction | duration | easing | notes |
|---|---|---|---|
| idle/swipe settle | 190ms | `ease` | ✅ ported as instant (`Duration.zero`) since idle never actually animates in this port (no swipe) — see item_row.dart's header for why that's equivalent here |
| sibling displacement | 200ms | `cubic-bezier(.2,.8,.2,1)` | ✅ implemented exactly |
| lifted | none (tracks finger) | — | ✅ implemented |
| checkbox background/border | 120ms | `ease` | ❌ **not implemented** — currently snaps instantly on check/uncheck |
| checkmark opacity fade-in | 120ms | `ease` | ❌ **not implemented** — currently appears/disappears instantly |
| grip color tint | 120ms | `ease` | ❌ **not implemented** — currently snaps instantly between muted/green |
| delete/swipe-check exit | 190ms | (transform, unspecified easing → browser default) | ❌ not implemented (swipe not implemented) |
| long-press hold | 300ms | — | ⚠️ mismatch, see §3 |

## 7. Feedback loops

- Haptic: `navigator.vibrate(14)` on entering reorder mode. ❌ not implemented (Android equivalent would need `HapticFeedback` or a vibration plugin capable of a specific duration).
- Toast, undo (delete): green, "`\"Name\" removed`" + Undo action, 4000ms countdown bar. ❌ Toast component doesn't exist yet (separate inventory item, `feedback/Toast`).
- Toast, info (AI categorization on add): "Sorted into `<Category>`", yellow "AI" tag, 2600ms, no action. ❌ same — not yet built, and not triggered by `ItemRow` itself anyway (triggered by the add-bar/list, out of this component's scope).

## 8. Composition

- `ItemRow` renders no other library components internally (checkbox and grip are inlined, per the prior extraction's finding — no separate `Checkbox`/`DragGrip` components exist in this project).
- Interactions on `ItemRow` are meant to *trigger* other components that don't exist yet: `EditItemSheet` (double-tap → open, seeded with name/quantity/unit) and `Toast` (undo-delete, AI-sorted). These are correctly out of `ItemRow`'s own scope but block full behavior parity until built.
- Sits inside a category-grouped list alongside `FmCategoryHeader` (derived, not yet owner-confirmed — see its own header comment) and, on the separate Categories-management screen, `CategoryRow` (not yet built).

---

## Summary for the owner

**Confirmed absent from the prototype** (not gaps, don't build unless you want new scope): cross-category drag-and-drop, auto-scroll while dragging, a distinct drop-target indicator.

**Confirmed present in the prototype but missing from what's built so far** — this is what "essential elements" were missed:
1. Single-tap-to-strike and double-tap-to-open-edit-sheet on the row body (§3) — currently the row body has no tap handling at all, only long-press-to-drag.
2. The `strike` visual state itself (§2) — independent of `checked`.
3. Swipe-left-to-delete and swipe-right-to-check, with their reveal colors/thresholds/exit animation (§3/§4).
4. Long-press hold duration is 300ms in the prototype vs. Flutter's stock ~500ms (§3) — needs a custom recognizer to match exactly.
5. Four small 120ms micro-transitions (checkbox fill/border, checkmark fade, grip tint) that currently snap instantly (§6).
6. Haptic feedback on entering reorder (§7).

Items 2–3 depend on components that don't exist yet (`EditItemSheet`, `Toast`) to be fully wired end-to-end, but `ItemRow` itself can still expose the right callbacks/state (`onStrike`, `onDelete`, `onEditRequested`) now and have a page wire them up later.

**Requesting approval to proceed on**: 1, 2 (strike state + callback), 3 (swipe gesture + callbacks, without requiring Toast/EditItemSheet to exist — just fire the callback), 4, 5, 6 — or your prioritization among them.
