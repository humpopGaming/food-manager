# Extraction Spec: Categories management screen (`lists/CategoryRow` + add-category bar)

**Source read**: `Food Manager.dc.html` (local mirror,
`specs/008-design-system-component-library/design-source/Food Manager.dc.html`),
read 2026-08-15 — the "CATEGORIES PAGE" markup block (lines ~189-217), the
"ADD CATEGORY BAR" block (lines ~355-365), and the full `catDown`/`catMove`/
`catUp`/`catCancel`/`deleteCat`/`addCat`/`onNewCatKey` event-handler logic
(lines ~1274-1397) plus the `categoriesView` render-model builder (lines
~1922-1955), which is the actual source of every `fgStyle`/`nameStyle`/
`gripStyle`/`delBgStyle`/`wrapStyle` value below. Also read
`components/lists/CategoryRow.jsx` (mirrored locally) for anatomy
cross-check — **it disagrees with `Food Manager.dc.html` on the name label**
(not uppercase, 15px/w600, no letter-spacing) and is treated as stale per
the spec's conflict rule (`Food Manager.dc.html` wins); the live prototype's
own inline `nameStyle` (uppercase, 700/1.2px tracking, locked/unlocked color
swap) is what's implemented below, matching what `lib/pages/
category_management_page.dart`'s pre-existing (pre-this-piece) row
implementation already did independently.

Existing counterpart read for context: `lib/pages/category_management_page.dart`
(pre-this-feature) already implements a working version of this screen —
add/rename-via-sheet/delete/drag-reorder wired to real repositories. Its
`ReorderableListView.builder(buildDefaultDragHandles: false, ...)` +
`ReorderableDelayedDragStartListener` + `proxyDecorator` (scale 1.03 +
shadow, matching the prototype's own lifted-row treatment) is the drag
mechanism being **preserved unchanged** per the owner's explicit
instruction — same precedent as `FmListRow` (see `ListsHome.md` and
`lists/list_row.dart`'s header). Its rename flow (double-tap → tap
`showRenameCategorySheet`, a bottom sheet with a drag handle and a "Done"
button) already matches the prototype's own "EDIT CATEGORY SHEET" block
structurally and is untouched by this piece.

---

## 1. Anatomy & layout

`FmCategoryRow` (one row of the reorderable category list):

- Outer wrapper: `overflow: hidden` when idle (`visible` only during an
  active reorder drag, irrelevant in Flutter — nothing needs to escape row
  bounds here since scale/shadow live in the page's own `proxyDecorator`,
  not the row), `1px solid borderSubtle` bottom rule (`transparent` while
  this exact row is lifted).
- Foreground content: `Row`, gap = density `sz.gap` (10/12/14), padding
  `${padV}px 16px ${padV}px 13px` (density `padV` 8/11/15, fixed
  13px-left/16px-right horizontal — identical numbers/shape to
  `FmItemRow`'s `rowPadXLeft`/`rowPadXRight`/density `rowPadY`, reused
  rather than re-declared) — this exactly matches `FmSpacing.itemRow[..]`'s
  existing `rowPadY`/`gap` per density, since both rows are driven by the
  same `ITEM_SIZES` map in the prototype (confirmed: `sz` in
  `categoriesView`'s builder is the *same* `ITEM_SIZES[s.itemSize]` object
  `ItemRow` uses, just reading its `.catName` field instead of `.name`).
- 3px left accent border, `borderLeft` (not a separate inner div, unlike
  the pre-existing Flutter row's redundant static-Container-plus-
  foregroundDecoration approach — folded into one `BoxDecoration.border`
  here): `locked ? border(#2b3139) : green(#1FD07A)` — **constant** whether
  idle, mid-drag-of-a-sibling, or lifted (locked rows can never be lifted,
  since `catDown` early-returns for `cat.locked`, so there is no
  "locked+lifted" combination to represent).
- Name: `flex:1 minWidth:0`, single line + ellipsis, uppercase (applied in
  Dart, `text-transform` has no `TextStyle` equivalent — same convention as
  `FmCategoryHeader`), `catName` size per density (12/12.5/13 — new
  `FmSpacing.itemRow[density].catNameSize` field, from `ITEM_SIZES`'s
  `catName` column, alongside the row's other per-density numbers), weight
  700, `1.2px` letter-spacing, color `locked ? textFaint(#5a6270) :
  textHi(#fff)`.
- Locked indicator (only when `locked`): a static badge, `6px 10px`
  padding, background `surfaceLocked` (`#14181c`), `1px solid border`,
  containing a 12×12 padlock outline (shackle arc + body rect, `stroke:
  textFaint`, `stroke-width:2`) + `LOCKED` label (`10px`/`700`/`0.8px`
  tracking/uppercase, `textFaint`). Matches `CategoryRow.jsx`'s locked
  badge glyph/copy exactly (that file's badge markup does agree with the
  prototype, only its *name label* styling disagreed).
- Drag grip (only when `!locked`): the same six-dot glyph as `ItemRow`'s/
  `FmListRow`'s grip (`ItemRowDragGrip`, reused directly, not
  re-implemented — third reuse of this glyph), size = density `sz.grip`
  (15/16/18, i.e. `FmSpacing.itemRow[density].gripSize`, same map again).
  Idle color `textDisabled(#454b54)`, tints `green` while this row is
  lifted (120ms `color` transition in the prototype — not separately
  ported; `ItemRowDragGrip`'s existing `active` flag + its own painter
  already recolors instantly, matching `FmListRow`'s precedent of not
  re-deriving a transition the shared glyph doesn't already support).
- No item/purchased count is rendered on the row itself: `categoriesView`
  computes a zero-padded `count` field, but the row template
  (`<!-- CATEGORIES PAGE -->` block, line ~201) never reads it — confirmed
  by grep, `cat.count` has no consuming `{{ }}` anywhere in the template.
  Not part of `FmCategoryRow`'s anatomy.

`FmAddCategoryBar` ("ADD CATEGORY BAR" block, lines 355-365):

- Outer bar: `10px 12px 12px` padding (T/R+L/B), `1px solid border` top
  rule, `canvas` background — identical shape to `FmAddListBar`'s outer
  bar, reusing `FmSpacing.addBarPadTop/X/Bottom`.
- `Row`, `10px` gap (`FmSpacing.addBarGap`): a single plain bordered text
  field (**no floating "Name" label**, unlike `FmAddListBar`/the
  shopping-list add bar — confirmed: the "ADD CATEGORY BAR" block's input
  has no sibling label `<div>`, unlike "ADD LIST BAR"'s), then a `56×48`
  pill submit button.
- Field: `48px` tall, `flex:1`, `0` radius, `16px` horizontal padding,
  background `surfaceCard` (`#1e2329`), `1px solid border`, placeholder
  **"New category…"** (not "Add a category…" — a real copy gap in the
  pre-existing page, corrected here), text `15px` regular weight,
  `textPrimary`.
- Submit button: `56×48`, fully round (`border-radius:9999px` — a pill,
  not the `10px`-radius square `FmAddListBar` uses; different shape,
  matching the pre-existing page's own button, not `FmAddListBar`'s), plus
  glyph (`M12 5v14 M5 12h14`, stroke `2.4`, matching the pre-existing
  page's `_PlusIconPainter` exactly). Background `green` when the trimmed
  field is non-empty, `greenMuted(#1b3b2c)` when empty
  (`addCatBtnStyle.background`), `transition: background .12s ease` — same
  120ms/`easeInOut` motion as `FmAddListBar`'s button
  (`FmMotion.addButtonBg`/`addButtonBgCurve`, reused, not redeclared).

## 2. Visual states

- **Idle, unlocked**: green left border, `canvas` background, `textHi`
  uppercase name, visible grip (`textDisabled`).
- **Idle, locked** ("Uncategorised"): muted `border`-color left border,
  `canvasAlt(#0d1013)` background (**distinct from the unlocked idle row's
  `canvas` — a real, easy-to-miss gap**: the pre-existing page's row used
  one flat background for every non-dragging row regardless of locked
  state; the prototype's own `fgStyle` builder gives locked rows a
  slightly-raised, always-on background even at rest, not just during a
  reorder), `textFaint` uppercase name, locked badge instead of a grip, no
  double-tap/swipe/drag affordance at all (`catDown`/`catUp`/`catMove` all
  no-op immediately for `cat.locked`).
- **Lifted** (this row is the one being long-press-dragged): `border`
  background, green left border (already green when idle too, so no
  visible change there), green-tinted grip. Scale/shadow are **not** part
  of `FmCategoryRow` itself — see composition note below, the page's own
  `proxyDecorator` (pre-existing, preserved unchanged) already supplies
  `scale(1.03)` + the `0 22px 46px rgba(0,0,0,.72)` shadow while this row
  is the active Flutter reorder-drag proxy, so a second copy inside the row
  would double it.
- **Sibling displaced during a reorder**: no distinct background/border in
  the prototype (same idle colors) — the row simply translates by
  `±rowH`. Not ported into `FmCategoryRow` at all: `ReorderableListView`
  owns this animation internally (identical reasoning to `FmListRow`, see
  `ListsHome.md` §4).
- **Swipe-in-progress** (dragging left, revealing delete): row translates
  by `dx` (clamped `[-170, 0]` — **one-directional only**, confirmed:
  `catMove` forces `sx = 0` whenever `dx > 0`, unlike `ItemRow`'s
  bidirectional `[-170, 170]` swipe-to-delete/swipe-to-check — categories
  have no "checked" state to swipe-right into), full-bleed red
  (`red/#f6465d`) reveal behind the row, opacity `1` only while a swipe on
  this row is active (`0` at rest), trailing-aligned trash-can icon
  (`stroke: checkGlyph/#181a20`, `22×22`, matching the icon already used
  for item-row/checked-item-row delete reveals elsewhere in the prototype).

## 3. Gestures

Everything below is read from `catDown`/`catMove`/`catUp`/`catCancel`
(lines 1318-1397). Locked categories never even start a gesture:
`catDown` is `if (cat.locked) return;` as its very first line, and `catUp`
re-checks `if (cat.locked) return;` before any tap-timing logic — so a
locked row has **no** double-tap, swipe, or drag at all, confirmed at both
ends of the gesture, not just gated at the UI layer.

- **Long-press-and-hold (≥300ms, <8px movement), row not locked**: enters
  reorder mode (`this._catLp = setTimeout(..., 300)`), fires
  `navigator.vibrate(14)` if available.
  - Flutter port: **preserved unchanged**, exactly like `FmListRow`. The
    pre-existing page already wraps its own grip zone in
    `ReorderableDelayedDragStartListener` (default hold threshold
    `kLongPressTimeout`, ~500ms, not re-tuned to the prototype's 300ms —
    changing that threshold would be touching drag *mechanics*, explicitly
    out of scope) inside a `ReorderableListView.builder
    (buildDefaultDragHandles: false, ...)`, and already fires
    `HapticFeedback.lightImpact()` in its `onReorderStart` callback
    (pre-existing, kept as-is). `FmCategoryRow` takes the row's `index`
    and wraps its own grip in `ReorderableDelayedDragStartListener`
    internally (same shape as `FmListRow`), so the page's existing
    `ReorderableListView.builder` + `proxyDecorator` need no changes at
    all beyond swapping what `itemBuilder` returns.
- **Reorder drag move**: `targetIndex = startIndex + round(dy / rowH)`,
  clamped to `[0, movableMax]` where `movableMax` is the index of the last
  *unlocked* category — i.e. a dragged category can never be dropped at or
  past the locked "Uncategorised" row's position, it always stays last.
  - Flutter port: **preserved unchanged** — the pre-existing
    `_handleReorder` already clamps the same way (`lockedIndex == -1 ?
    newIndex : newIndex.clamp(0, lockedIndex)`), independently arriving at
    the identical rule. Confirmed matching, not a gap.
- **Horizontal swipe (>8px slop, `|dx| > |dy|`), row not locked**:
  `dx` clamped to `[-170, 0]` (right-drag forced to 0, see §2). Release
  with `dx < -95`: `deleteCat` — animates the row to `dx: -400` over
  **190ms** (`ease`), then (after that same 190ms, via `setTimeout`)
  actually removes the category from state and fires the "`<Name>` moved
  to Uncategorised" info toast. Release inside the threshold: snaps back
  to `dx: 0` over the same 190ms `ease`.
  - Flutter port for this piece: `FmCategoryRow` owns this gesture itself
    (a `GestureDetector.onHorizontalDrag*` on the row body, separate from
    the grip's own `ReorderableDelayedDragStartListener`, so there's no
    gesture-arena conflict — same "swipe zone excludes the grip's private
    long-press-drag zone" split `FmItemRow`'s header already documents for
    checkbox-vs-name). This is genuinely new implementation, not a
    preserved mechanic: the pre-existing page used a stock `Dismissible`
    (Flutter's own ~40%-of-row-width threshold, no red-reveal color
    tuning, no exit-then-mutate two-step, no zero-clamped right side) as a
    stand-in, which is a real fidelity gap against the prototype's tuned
    93px/-170px/190ms numbers — corrected here to trace exactly to
    `catMove`/`catUp`/`deleteCat`'s literals above. `onSwipeDelete` fires
    only *after* the 190ms exit animation completes, matching the
    prototype's own delay-then-mutate order (so the caller's `setState`
    removal doesn't visibly cut the animation short).
- **Double-tap (two taps on the same row within 300ms), row not locked**:
  opens the (pre-existing, unchanged) rename sheet. Confirmed timing:
  `(now - last.time) < 300` (line 1390) — a **plain tap has no action at
  all** in this prototype (unlike `ItemRow`'s single-tap-to-strike or
  `FmListRow`'s single-tap-to-open): `catUp`'s non-swipe/non-reorder branch
  only ever records `_lastCatTap` or opens the sheet, nothing fires on a
  lone tap. Matches the page's own permanent "DOUBLE-TAP TO EDIT" header
  hint.
  - Flutter port: `FmCategoryRow` exposes a plain `onDoubleTap` callback
    using Flutter's own double-tap gesture recognizer (no `onTap` sibling
    given, so a single tap resolves to nothing after the arena's own
    `kDoubleTapTimeout`, 300ms — matching the prototype's window exactly,
    same reasoning `FmListRow` used for its tap/double-tap pair). This
    **replaces** the pre-existing page's own hand-rolled 260ms timer
    (`_pendingSingleTaps`/`_doubleTapWindow`), which was close but not
    exact — a small, real fidelity fix, not a preserved mechanic (this is
    tap-disambiguation, not the drag-reorder machinery the owner's
    instruction protects).

## 4. Drag & drop semantics

- Reorder is a **flat, single list of this list's categories**, movable
  range `[0, movableMax]` where `movableMax` excludes the locked row (see
  §3) — no cross-group concept exists (categories aren't nested/grouped by
  anything else). No auto-scroll logic in `catMove` (only clamps to
  `[0, movableMax]`); `ReorderableListView` supplies its own auto-scroll
  near viewport edges for free, a strict improvement, not a gap.
- Drop-target feedback: displaced siblings shift by `±rowH` over `.2s
  cubic-bezier(.2,.8,.2,1)` (`FmMotion.displace`/`displaceCurve`, same
  token `FmItemRow`/`FmListRow` already reference) — owned by
  `ReorderableListView` internally, not re-wired into `FmCategoryRow`
  (identical reasoning to `FmListRow`, see `ListsHome.md` §4).
- No "drag a category onto another to merge/nest" affordance exists
  anywhere in the drag engine — confirmed by the same exhaustive-search
  method `ItemRow.md` used (no `dropTarget`/`targetCategory`/`overCat`-
  shaped state anywhere in `catDown`/`catMove`/`catUp`).

## 5. Data behavior

- `categoriesView` = `getOrderedCategories(activeList)` (per-list
  `categoryOrder`), one row per category including the always-present,
  always-last, locked `Uncategorised` (`id: 'uncat'`) seeded by
  `defaultCategories()` — same locked-catch-all `ItemRow.md` §5 documents.
- Add: `addCat()` trims the input, no-ops on empty, else creates
  `{ id: 'cat_' + seq, label: titleCase(raw) }`, **inserted immediately
  before the locked category** in both the categories array and every
  list's `categoryOrder` (never appended after it) — the pre-existing
  page's `_commitAdd` already replicates this insertion rule correctly.
  **Gap in title-casing, fixed here**: the pre-existing page only
  uppercased the string's very first character
  (`raw[0].toUpperCase() + raw.substring(1)`), not the prototype's full
  `titleCase` (trim, collapse internal whitespace, uppercase *every*
  word's first letter) — `FmAddCategoryBar` now applies the exact same
  `fmTitleCase` helper `FmAddListBar` already exports (reused, not
  reimplemented) before invoking `onSubmit`, closing this gap the same way
  `ListsHome.md` §5 closed it for list names.
- Delete: `deleteCat` removes the category from `categories`, strips it
  from every list's `categoryOrder`, and **reassigns every item that was
  in it to `'uncat'`** (never deletes the items themselves) — the
  pre-existing page's `CategoryRepository.delete` call is assumed (out of
  this piece's scope, per FR-010 — service-layer contracts untouched) to
  already implement this reassignment; the toast text `"<Name> moved to
  Uncategorised"` (not "deleted") confirms the prototype's own mental
  model of this operation, and the pre-existing page's toast copy already
  matches it verbatim.
- Rename: unchanged, sheet-based, out of this piece's scope (pre-existing
  `showRenameCategorySheet` + `CategoryRepository.rename`).
- Locked rows are excluded from delete (`deleteCat`'s `if (cat.locked)
  return`) and from reorder's movable range (§3) — both already enforced
  by the pre-existing page (`_isLocked` guards `_delete`/gates
  `draggable`) and re-confirmed here against the prototype's own guards.

## 6. Motion

| interaction | duration | easing | notes |
|---|---|---|---|
| swipe live-drag | none (tracks finger) | — | `noAnim` while actively swiping |
| swipe snap-back | 190ms | `ease` (`Curves.ease`, CSS `ease`'s exact cubic-bezier equivalent) | new `FmMotion`/`FmSpacing` swipe tokens, shared shape with `ItemRow`'s still-unbuilt swipe (§3 of `ItemRow.md`) |
| swipe delete-exit | 190ms | `ease` | translates to `dx:-400`, then removal is deferred until the animation finishes |
| sibling displacement | 200ms | `cubic-bezier(.2,.8,.2,1)` | owned by `ReorderableListView`, not re-ported (§4) |
| grip color tint | 120ms | `ease` | not separately ported — `ItemRowDragGrip`'s `active` flag recolors instantly, same as every other reuse of this glyph |
| add-bar submit button background | 120ms | `ease` (`FmMotion.addButtonBg`/`addButtonBgCurve`) | reused verbatim from `FmAddListBar` |
| long-press hold | 300ms in prototype | — | Flutter's stock `ReorderableDelayedDragStartListener` default (~500ms) preserved unchanged, same documented mismatch as `ItemRow.md`/`ListsHome.md` |

## 7. Feedback loops

- Haptic: `navigator.vibrate(14)` on entering reorder — already ported as
  `HapticFeedback.lightImpact()` in the pre-existing page's
  `onReorderStart`, preserved unchanged.
- Toast, info (add): `"<Name> added"` — pre-existing page's own inline
  toast implementation (not the shared `Toast` design-system component,
  which doesn't exist yet per `design.dart`'s "Status: partial" note),
  unchanged by this piece.
- Toast, info (delete): `"<Name> moved to Uncategorised"` — same, unchanged.
- No haptic is fired on a successful swipe-delete release in the prototype
  (only the reorder long-press vibrates) — confirmed, `deleteCat` has no
  `vibrate` call.

## 8. Composition

- `FmCategoryRow` contains: `ItemRowDragGrip` (reused directly, third
  reuse alongside `FmItemRow`/`FmListRow`), a locked-badge painted inline
  (no separate component, same "not independently exported" treatment as
  every other inline badge/checkbox/grip in this library), a trash-icon
  painted inline for the swipe reveal.
- `FmCategoryRow` triggers, but does not itself render: the rename sheet
  (`showRenameCategorySheet`, pre-existing, page-level, invoked from
  `onDoubleTap`) and the page's own inline toast (invoked from
  `onSwipeDelete`/the add bar's `onSubmit`) — both stay page-level per
  FR-010's "presentation layer only" boundary for this piece, same
  reasoning `ListsHome.md` §8 used for `FmListRow`/`FmAddListBar`.
- `FmAddCategoryBar` contains no other library component (different button
  shape from `FmAddListBar`'s — a `9999px` pill vs. a `10px`-radius square
  — so no reuse there; its plus-glyph painter is a near-duplicate of
  `FmAddListBar`'s own, kept private/inline per this library's existing
  "no shared painter file" convention).
- Scale/shadow while lifted is deliberately **not** part of
  `FmCategoryRow` — the page's own pre-existing `proxyDecorator` (scale
  1.03 + `0 22px 46px rgba(0,0,0,.72)` shadow) already supplies it during
  the native Flutter reorder-drag proxy, and this piece must not rebuild
  or duplicate that (owner's explicit drag-preservation instruction).

---

## Summary for the owner / flagged gaps

**Confirmed present in the prototype but missing or wrong in the
pre-existing page** (fixed by this piece):
1. Swipe-to-delete was a stock `Dismissible` approximation, not the
   prototype's tuned one-directional `[-170,0]`/`-95` threshold/190ms
   red-reveal-then-mutate sequence (§3).
2. Locked row's idle background (`canvasAlt`/`#0d1013`) was never
   distinguished from an unlocked idle row's `canvas` background (§2).
3. Add-bar placeholder copy was "Add a category…", prototype says "New
   category…" (§1).
4. Add-bar title-casing only capitalized the first character of the whole
   string, not the prototype's per-word `titleCase` (§5).
5. Double-tap window was a hand-rolled 260ms timer, prototype (and
   Flutter's own default) is 300ms (§3).

**Confirmed absent from the prototype** (not gaps, out of scope): swiping
right (categories have no "checked" state), cross-category-list drag/nest,
auto-scroll, a distinct drop-target indicator, any count badge on the row
itself.

**No screenshots available locally** (per this project's README) — every
value above traces to `Food Manager.dc.html`'s CSS-in-JS literals, not a
pixel reference. If the swipe-reveal red, the locked badge's shade, or the
190ms exit feel visually off on-device, that's the first thing to
re-check against the real prototype (`DesignSync`, orchestrator-only) or a
screenshot fetch.
