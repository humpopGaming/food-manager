# Extraction Spec: `lists/EditItemSheet`

**Status**: Draft — presented for owner approval per FR-005b/FR-005a, written before any Dart
below `FmEditItemSheet` existed. The sheet is triggered by a double-tap on an `ItemRow`'s name
(see `ItemRow.md` §3/§8 — `openEditItem`, seeded with the item split into `name`/`quantity`/
`unit`); this is that sheet.

**Source read**: `Food Manager.dc.html`'s `<!-- EDIT ITEM SHEET -->` markup (lines 382-425) and
`openEditItem`/`closeEditSheet`/`toggleNotesExpanded`/`onEditNameInput`/`onEditQuantityInput`/
`onEditUnitInput`/`onEditNoteInput`/`adjustQuantity`/`onIncrementQty`/`onDecrementQty`/
`selectUnit`/`onEditDone`/`onSheetDragDown`/`onSheetDragMove`/`onSheetDragUp` (lines 930-1000ish),
plus the style object literals `editSheetBackdropStyle`/`editSheetStyle`/`editContentWrapStyle`/
`editInputFieldStyle`/`editDoneTextStyle`/`fieldBoxStyle`/`floatingLabelStyle`/
`floatingInputStyle`/`stepBtnStyle`/`unitChips`/`chipStyle`/`moreOptionsRowStyle`/
`moreOptionsLabelStyle`/`moreOptionsChevronStyle`/`noteFieldWrapStyle` (lines ~2154-2175).
Cross-checked against `components/core/Chip.jsx` (mirrored) for the unit-chip's selected/
unselected visual contract, since the live sheet's own `chipStyle` does not encode selection at
all (see §2's flagged gap). Also read `lib/widgets/edit_item_sheet.dart` (the pre-existing ad hoc
implementation this replaces) and `ShoppingListScreen.md` §4 (the add-bar's sibling stepper
pattern — deliberately NOT reused as-is, see §8). Read 2026-08-15.

---

## 1. Anatomy & layout

Composed on the shared `FmBottomSheet` shell (handle + built-in "Done" link, same convention as
`FmEditCategorySheet` — one panel, no custom header needed). Below the shell's Done row, content
padding `0 20px 24px` (`editContentWrapStyle`), column, `gap:12px`:

1. **Name field** — full-width, `editInputFieldStyle`: height `46px`, padding `0 14px`, background
   `colors.canvas` (`#0b0e11`), `1px` `colors.border` (`#2b3139`), radius `6px`, text `15px`
   `colors.textHi`, placeholder "Item name", `maxlength=40` (`nameMaxLength`).
2. **Quantity/Unit/Stepper row** — `gap:10px`, `flex-shrink:0`:
   - Quantity field box (`fieldBoxStyle`, `flex:1`): height `46px`, padding `5px 12px 0`, same
     canvas/border/radius as above, column layout — floating label "QUANTITY" (`10px`/`w700`/
     `0.5px` tracking/uppercase/`colors.textMuted`) above a borderless `15px`/`colors.textHi`
     input, no placeholder (starts pre-filled or empty).
   - Unit field box (`fieldBoxStyle`, same shape): floating label "UNIT", input placeholder
     "lbs, kg, box…".
   - Decrement button (`stepBtnStyle`): `46x46`, radius `14px`, background `colors.green`, glyph
     "−", `20px`/`w700`.
   - Increment button (`stepBtnStyle`): same shape, glyph "+".
3. **Unit chips row** — `gap:6px`, wrap, `margin-top:-2px`, `flex-shrink:0`: four pill chips
   (`L`/`kg`/`mL`/`g`, from `unitChips`), each tapping `selectUnit(label)` which writes straight
   into the unit field's value.
4. **"More options" row** (`moreOptionsRowStyle`): flex row, space-between, padding `4px 2px`,
   label "MORE OPTIONS" (`11px`/`w700`/`1.2px` tracking/uppercase/`colors.textMuted`) + a 14x14
   chevron (`M6 9l6 6 6-6`, static stroke `#5a6270` in the prototype — ported as
   `colors.textFaint`, theme-aware, see §2) that rotates 180° when expanded.
5. **Note field** (inside the collapsible `noteFieldWrapStyle` wrapper) — same `fieldBoxStyle`
   shape as quantity/unit, floating label "Note", placeholder "Add a note…", `maxlength=40`.

## 2. Visual states

- **Default** — as above.
- **Quantity/Unit/Note fields** — no distinct disabled/error/focus styling documented in the
  prototype (plain bordered boxes throughout); none invented here per FR-010/YAGNI.
- **Stepper buttons (+/-)** — always rendered as `colors.green` background regardless of the
  current quantity value; no disabled state exists in the prototype even at the `0` floor
  (`adjustQuantity` just clamps, the buttons stay tappable). Glyph color: `colors.checkGlyph` —
  chosen because it is this library's existing "text/icon sitting on a green surface" token
  (already used by `ItemRow`'s checkmark), confirmed contrast-safe in **both**
  `FmAppTheme.dark()` (`checkGlyph #181A20` on `green #1FD07A`) and `FmAppTheme.light()`
  (`checkGlyph #FFFFFF` on `green #12925A`) — this is the known "fixed icon color ignoring theme"
  bug class from this build-out's history, explicitly checked and avoided by using the
  theme-flipped token instead of a literal.
- **Unit chip selected/unselected — flagged gap, not a straight port.** The live prototype's own
  `chipStyle` (line 2175) is a single static style object with **no** conditional on whether
  `chip.label === editingItem.unit` — reading the actual render loop (`sc-for`/`chip.onSelect`),
  every chip renders identically regardless of which unit is currently selected. This is
  confirmed by grep: no `isSelected`/`selectedUnit`/`editingItem.unit ===` comparison exists
  anywhere near the chip markup or its style function. This reads as a prototype oversight, not a
  deliberate "no selection feedback" design: `components/core/Chip.jsx` (the same project's own
  reference component for this exact chip) *does* implement a `selected` prop with distinct
  green-filled vs. outline styling, and shipping a set of mutually-exclusive selectable chips
  with zero visual feedback would be a real usability regression, not a faithful port of intended
  behavior. **Decision**: `FmChip` is built with `Chip.jsx`'s full `selected` contract (filled
  `colors.green` background + `1px` `colors.green` border + `colors.checkGlyph` text when
  selected; transparent background + `1px` `colors.border` border + `colors.textMuted` text when
  not), and `FmEditItemSheet` wires it to the sheet's live `unit` field value so the currently
  selected unit is visibly highlighted. Flagged explicitly per this piece's brief ("no screenshots
  — flag pixel-value gaps rather than guess") — no pixel value is being guessed here, but the
  *behavior* is a judgment call the owner should confirm.
- **Collapsed vs. expanded note section** — `noteFieldWrapStyle`: `max-height: 0 → 52px`,
  `opacity: 0 → 1`, chevron un-rotated → rotated 180°. See §6 for exact motion.
- **Note section's initial expand state on open — flagged, literal-port decision.**
  `openEditItem` unconditionally sets `notesExpanded: false` on every open, **even when the item
  being edited already has a non-empty note** — there is no branch that starts expanded when
  `item.note` is truthy. This looks like it could hide existing user data behind a collapsed
  section unless the user notices "More options" and taps it. Confirmed by reading `openEditItem`
  in full (`this.setState({ editingItem: {...}, sheetOpen: false, sheetDragDy: 0,
  notesExpanded: false })` — the literal, only assignment). Ported exactly as observed (always
  starts collapsed) per FR-005's "prototype wins" rule and FR-010 (don't invent new behavior) —
  flagged here as a UX quirk worth an explicit owner call, not silently fixed.

## 3. Gestures

- **Tap quantity `-`**: `adjustQuantity(-1)`, clamped at floor `0`.
- **Tap quantity `+`**: `adjustQuantity(1)`.
- **Direct edit of quantity/unit/note/name fields**: plain text input, no formatter/heuristic in
  the prototype (bare `<input onInput>`, no digit-only restriction even on the quantity field).
  Ported as plain `TextEditingController`s with **no** `onChanged` length-based paste-vs-typing
  heuristic of any kind — this is the exact bug class ((b) in this build-out's history) flagged
  for extra care; confirmed inapplicable here the same way `FmEditCategorySheet` confirmed it
  inapplicable for its own single field.
- **Tap a unit chip**: `selectUnit(label)` — overwrites the unit field's value outright (does not
  append/toggle).
- **Tap "More options" row**: `toggleNotesExpanded()` — flips the note section's collapsed state.
- **Tap "Done"**: `onEditDone()` — commits (see §5) and closes.
- **Drag the handle down past 80px**: dismisses without committing (shared `FmBottomSheet`
  behavior, same threshold/curve as every other sheet — see `bottom_sheet_shell.dart`).
- **Tap the backdrop**: `onEditBackdropClick` → `closeEditSheet()` — dismisses without committing
  (shared shell behavior, same as `FmEditCategorySheet`).

## 4. Drag & drop semantics

None — this sheet has no drag-reorder or drop-target concept of its own (only the shared
handle-drag-to-dismiss, covered by `FmBottomSheet` and not re-tested per-sheet beyond what
`edit_category_sheet_test.dart` already established as the pattern).

## 5. Data behavior

- Seeded from an already-split `name`/`quantity`/`unit`/`note` (the split from a combined
  `item.qty` string into `quantity`/`unit` happens in `_splitQty`, upstream of this sheet — not
  this sheet's own concern; the Flutter `ShoppingItem` model already stores `quantity`
  (`double?`) and `unit` (`String?`) as separate fields, so no equivalent splitting is needed on
  the Flutter side at all).
- **Commit rule on Done — preserved from the existing ad hoc widget, not the prototype's literal
  string-concatenation model** (`[ei.quantity, ei.unit].filter(Boolean).join(' ')`): the
  prototype's `qty` is a single combined display string because its own `ShoppingItem`-equivalent
  models quantity that way, but Flutter's `ShoppingItem.quantity`/`unit` are already separate
  typed fields, and `lib/widgets/edit_item_sheet.dart`'s existing `_done()` already bridges that
  gap correctly (trim name, fall back to the original if empty; `double.tryParse` the quantity
  text; blank-to-`null` for unit/note). Per FR-010 ("must not change domain behavior"), this
  sheet keeps that exact bridging logic rather than re-deriving it from the prototype's
  string-join, which doesn't map onto the real model.
- Empty/whitespace-only **name** on Done: falls back to the original name (matches
  `(ei.name || '').trim() || it.name` — never lets the name go blank).
- Empty/whitespace-only **unit**/**note** on Done: becomes `null` (matches the existing widget;
  the prototype's own equivalent is an empty-string fallback, `null` is the correct Dart
  translation already established).
- Backdrop-tap and drag-to-dismiss never commit (matches `closeEditSheet` never touching item
  state, same convention as `FmEditCategorySheet`'s backdrop/drag paths).

## 6. Motion

| interaction | duration | easing | notes |
|---|---|---|---|
| sheet open/close | 280ms | `cubic-bezier(.22,.9,.32,1)` | shared `FmBottomSheet` — not re-implemented here |
| drag-to-dismiss snap-back | 280ms | `cubic-bezier(.22,.9,.32,1)` | shared `FmBottomSheet` |
| backdrop fade | 250ms | `ease` | shared `FmBottomSheet`/`showModalBottomSheet` barrier |
| more-options chevron rotate | 200ms | `ease` | new tokens, `FmMotion.moreOptionsChevron`/`moreOptionsChevronCurve` |
| note field max-height | 280ms | `cubic-bezier(.22,.9,.32,1)` | new tokens, `FmMotion.noteFieldExpand`/`noteFieldExpandCurve` |
| note field opacity | 200ms | `ease` | new tokens, `FmMotion.noteFieldOpacity`/`noteFieldOpacityCurve` (kept separate from the chevron's own 200ms/ease per this project's "same numbers, different semantic source, separate constants" convention — see `FmSpacing`'s `categorySwipe*` comment for precedent) |

## 7. Feedback loops

None observed — no toast, no haptic, no undo affordance tied to this sheet. Committing silently
updates the item; the caller (`shopping_list_page.dart`'s `_handleNameDoubleTap`) is responsible
for anything beyond that (already out of this component's scope, matches `ItemRow.md`'s framing
of what a component itself owns vs. what its caller wires up).

## 8. Composition

- Sits inside the shared `FmBottomSheet` shell (handle, drag-to-dismiss, built-in Done slot) —
  same composition pattern as `FmEditCategorySheet`.
- Introduces `FmChip` (new, `lib/design/core/chip.dart`, sourced from `components/core/Chip.jsx`)
  for the unit-selection row. Confirmed via `lib/design/design.dart` and the `lists/` directory
  listing that no chip-like component exists yet anywhere in the library — this is the first.
- **Stepper — NOT reused from `FmAddItemBar`, and that's a deliberate divergence, not an
  oversight.** `FmAddItemBar`'s stepper (`ShoppingListScreen.md` §4) adjusts a bare integer
  `newItemQty` via tiny caret buttons stacked in a 30px column inset into the field itself, styled
  to match that bar's compact `72px`-tall footprint. This sheet's stepper is structurally
  different: two full `46x46` free-standing green circular-radius buttons beside the field (not
  inset carets), adjusting a value that can be fractional (`parseFloat`, not integer-only), with
  its own distinct `stepBtnStyle`. Building a "shared stepper widget" to cover both would force
  one of the two to bend its actual visual contract for no reuse benefit (YAGNI) — confirmed by
  re-reading both prototype blocks side by side, they are simply two different controls that
  happen to both increment a number, not one control skinned two ways.
- Triggered by `ItemRow`'s double-tap (see `ItemRow.md` §3/§8); the caller
  (`lib/pages/shopping_list_page.dart`) owns opening/seeding/persisting the result, unchanged by
  this piece (FR-010).

---

## Summary for the owner

**New component**: `FmChip` (`lib/design/core/chip.dart`), the first `core/` component in the
library, built with a real `selected` state per `Chip.jsx` even though the live prototype's own
edit-item sheet doesn't visually wire that state up (§2) — flagged for confirmation rather than
silently invented or silently left broken.

**Literal-port judgment calls needing owner sign-off**:
1. Unit chips visually reflect the selected unit (§2) — the prototype's own markup doesn't do
   this; `Chip.jsx`'s reference contract does. Built with feedback; please confirm this is
   wanted, not a scope-creep addition.
2. The note section always starts collapsed on open, even when the item already has a note (§2)
   — ported exactly as the prototype behaves, flagged as a possible real UX gap rather than
   silently "fixed" to auto-expand when a note exists.

**Confirmed absent, not built**: any disabled state on the stepper buttons, any error/validation
state on any field, any toast/haptic feedback, any drag-and-drop concept beyond the shared sheet
dismiss gesture.
