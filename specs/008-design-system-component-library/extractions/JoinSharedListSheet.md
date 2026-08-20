# Extraction: Join Shared List Sheet

Source: Claude Design project containing the working prototype
(`766524e8-d2c7-4bfd-afa8-538a20382724`), `Food Manager.dc.html`'s "JOIN
SHEET" block (`joinSheetOpenState`/`joinBackdropStyle`/`joinSheetStyle`,
lines ~611-636) and its `openJoinSheet`/`closeJoinSheet`/
`onJoinDigitChange`/`onJoinDigitKeyDown`/`onJoinDigitPaste`/
`submitJoinCode` handlers plus the `joinBoxes`/`joinBtnStyle` render-prop
builders (lines ~1641-1694, ~2209-2224). No `components/` `.prompt.md`
entry exists for this element — same "no inventory entry" fallback
`ConfirmDialogs.md`/`CollaboratorsSheet.md` used. Read 2026-08-15.

No screenshots were available locally for this component (not mirrored,
per `design-source/README.md`); every value below traces to the prototype's
own inline JS style objects, which are unambiguous (literal px/hex values),
so nothing here blocks on a screenshot.

## 1. Anatomy & layout

- Sheet title row: "Accept shared list" (18px/700/white) + trailing "Done"
  text link (green, closes sheet) — the prototype's own header row, not the
  shared shell's Done slot (see Translation decisions).
- Helper copy: "Enter the 5-digit code someone sent you to add their list
  to your account." — 13px, line-height 1.5, `#707a8a` (`textMuted`),
  padding `0 20px 20px`.
- Digit row: `display:flex; gap:10px`, centered column
  (`align-items:center`) in a `padding:0 20px 30px` wrapper. Five `<input>`
  boxes, one per digit (`joinBoxes`, `hint-placeholder-count="5"`):
  - Box: `width:48px; height:56px; text-align:center; background:#0b0e11`
    (canvas); border `1px solid` — `#FCD535` (yellow) when the box holds a
    digit, `#2b3139` (border) when empty; `border-radius:8px`; text
    `color:#fff`; `font-family:'JetBrains Mono', monospace; font-size:22px;
    font-weight:700`; `outline:none`; `transition: border-color .15s ease`.
  - `inputmode="numeric" maxlength="1"` on the underlying `<input>`.
- Error text: shown only when `joinError` is truthy, directly under the
  digit row — `font-size:12px; color:#f6465d` (red/danger),
  `margin-top:10px`.
- Join button: "Join list" — `height:46px; padding:0 22px;
  border-radius:9999px` (pill); `margin-top:16px`; enabled look
  (`background:#FCD535`/yellow, `color:#181a20`) when all 5 `joinDigits`
  are non-empty, disabled look (`background:#1b3b2c` — `greenMuted`,
  `color:#5a6270` — `textFaint`) otherwise; `font-size:14px;
  font-weight:700`.
- Whole sheet: `Food Manager.dc.html`'s own bottom-sheet chrome (drag
  handle, `#1e2329` card, `16px` top radius, `0 -18px 40px rgba(0,0,0,.5)`
  shadow, `.28s cubic-bezier(.22,.9,.32,1)` open/close) — identical to
  every other sheet, already implemented once as the shared `FmBottomSheet`
  shell (`bottom_sheet_shell.dart`). This component composes that shell
  rather than re-implementing the chrome (see Composition, §8).

## 2. Visual states

- **Empty**: all 5 boxes show empty value, border `#2b3139`, Join button
  disabled look, no error text.
- **Partially filled**: filled boxes get the yellow border individually
  (per-box, not all-or-nothing); Join button stays in the disabled look
  until the 5th digit lands — `joinBtnStyle` keys off
  `s.joinDigits.every(d => d)`, not partial fill.
- **Filled (all 5 digits present)**: every box has the yellow border; Join
  button flips to the enabled look (yellow bg, dark text). This is a purely
  derived visual state, not a separate mode — `submitJoinCode` is still
  only invoked on tap.
- **Error (invalid/expired code)**: `onJoinDigitChange`/`onJoinDigitPaste`
  both clear `joinError` as soon as the user edits a box again, but neither
  `submitJoinCode` (the only place `joinError` is *set*, and only for the
  local "fewer than 5 digits" case) nor the box `style` builder
  (`joinBoxes`, §1 above) reference `joinError` for styling — the boxes'
  border color depends only on whether a value is present, never on error.
  **Gap flagged**: the prototype's `submitJoinCode` only ever sets
  `joinError` to the local validation string `'Enter all 5 digits'` — there
  is no server round-trip in the prototype (`submitJoinCode` synchronously
  fabricates a fake "Priya's shopping list" and always succeeds), so the
  prototype has **no observed rendering for a server-rejected code**
  (invalid/expired/already-used) at all. The real Flutter callsite
  (`InviteService.redeemInvite`) *does* distinguish those three failure
  reasons (`RedeemFailureReason.notFound/alreadyRedeemed/expired`,
  `join_household_sheet.dart`'s pre-existing `_messageFor`), so this
  component reuses the same error-text slot/styling (`12px`, red, below the
  digit row) for those messages too — a translation decision extending the
  prototype's single local-validation error string to the three real
  service failure strings the pre-existing page already had, using the
  *same visual treatment* (no box-level red border exists in the prototype
  to port, so none is added — pure text-only error state, exactly as
  observed).
- **Loading (submitting)**: none observed in prototype — `submitJoinCode`
  is synchronous with no in-flight state. The pre-existing Flutter page
  (`join_household_sheet.dart`) already added a `_loading` bool (disables
  the field, spinner in the Join button) to cover the real async
  `redeemInvite` call; this component preserves that same behavior as a
  translation decision (necessary because the real join is a network call,
  unlike the prototype's fake one).
- **Success**: none observed as a persistent in-sheet state in the
  prototype — `submitJoinCode` appends the list and immediately closes the
  sheet (`joinSheetOpen: false`) in the same `setState`, then fires a toast
  (§7). The pre-existing Flutter page instead shows a brief in-sheet
  confirmation ("You've joined the shared list.") before the caller closes
  it — kept as-is (see §7/Composition) since it's the caller's job to close
  the sheet, and it gives the user something to read for the brief window
  before that happens.
- **Disabled/locked**: none observed — no locked variant of this sheet
  exists in the prototype.

## 3. Gestures

- **Typing a digit** (`onJoinDigitChange`): keeps only the last character
  typed into a box (`v.slice(-1)`), strips non-digits
  (`replace(/\D/g, '')`), clears `joinError`, and — if a non-empty digit
  was entered and this isn't the last box (`i < 4`) — auto-advances focus
  to `joinbox-(i+1)`.
- **Backspace on an empty box** (`onJoinDigitKeyDown`): if `Backspace` is
  pressed and the current box is already empty and it isn't the first box
  (`i > 0`), moves focus to `joinbox-(i-1)` **and clears that previous
  box's value** in the same handler. (Backspace on a *non-empty* box just
  does the browser's normal single-character delete within that box —
  no explicit handler needed for that case, it's default `<input>`
  behavior.)
- **Arrow keys** (`onJoinDigitKeyDown`): `ArrowLeft`/`ArrowRight` move
  focus to the previous/next box (when not already at an edge) without
  altering any value.
- **Enter key** (`onJoinDigitKeyDown`): invokes `submitJoinCode` from
  whichever box has focus (does not require the 5th box to be focused).
- **Paste** (`onJoinDigitPaste`, bound to every box): reads clipboard text,
  strips non-digits, takes up to the first 5 digits
  (`replace(/\D/g, '').slice(0,5)`); if that yields zero digits the paste
  is a no-op (early return, existing values untouched — `preventDefault`
  already ran so nothing pastes into the raw input either). Otherwise it
  **replaces all 5 boxes at once** — `d = ['','','','','']` then fills
  `d[idx] = ch` only for the pasted digits, leaving any boxes beyond the
  pasted length empty (so pasting a 3-digit string fills boxes 0-2 and
  *clears* 3-4, it does not merge with existing values) — and clears
  `joinError`. Focus then moves to the box at
  `min(digits.length, 5) - 1` (the last box that received a pasted digit,
  or box 0 if only one digit was pasted).
- **Tap Join button**: invokes `submitJoinCode`.
- **Long-press / swipe**: none observed on this sheet's content (the
  shared shell's handle-drag-to-dismiss still applies, per Composition).

## 4. Drag & drop semantics

None observed in prototype — this sheet has no drag/drop content, only the
shared shell's handle-drag-to-dismiss (already implemented by
`FmBottomSheet`, not re-specified here).

## 5. Data behavior

- The 5 boxes together form one 5-character numeric code string
  (`joinDigits.join('')`).
- `submitJoinCode`'s only local validation: `code.length < 5` sets
  `joinError = 'Enter all 5 digits'` and returns without calling anything
  else. This is effectively unreachable in this component's real usage
  since the Join button is only enabled once all 5 digits are present
  (§2) — kept anyway as a defensive guard (Enter-key submission from a
  partially-filled box can still reach `submitJoinCode` per §3).
- On success, the prototype fabricates a new list object client-side and
  appends it to `state.lists` — i.e., **joining is additive**: the new
  shared list is added alongside whatever lists already exist, never
  replacing device state. This matches (and is superseded in authority by)
  the real `InviteService.redeemInvite` contract already documented in
  `invite_service.dart`'s own header comment: "joining appends a brand new
  list to Lists Home... never replacing them."
- On failure, the prototype has no failure path to observe (§2) — the real
  service call throws `RedeemException(reason)` for a non-2xx response,
  distinguishing `notFound` (404) from `alreadyRedeemed`/`expired` (409 +
  `reason` field), or lets any other exception (e.g. network) propagate.
  This component's `onSubmit` callback contract mirrors that: an awaited
  `Future<void> Function(String code)` that either resolves (success) or
  throws (any exception — the component doesn't know about
  `RedeemException` specifically, matching `FmShareListSheet`'s and
  `FmCollaboratorsSheet`'s precedent of caller-owned service semantics).
  The caller (the rebuilt `join_household_sheet.dart`) is what interprets
  a thrown `RedeemException` into the three distinct messages.

## 6. Motion

- Box border-color transition: `transition: border-color .15s ease` when a
  box's value changes empty <-> filled.
- Join button: no explicit transition property observed on `joinBtnStyle`
  in the prototype (background/color flip instantly with `joinComplete`) —
  "none observed in prototype" for the button's own state change; kept as
  an instant flip rather than inventing an animation for it.
- Sheet-level open/close/backdrop/drag-to-dismiss motion is entirely the
  shared shell's (`FmBottomSheet`) — not re-specified here, see
  Composition.

## 7. Feedback loops

- On successful join, the prototype's `submitJoinCode` fires
  `this.showToast({ kind: 'info', text: 'Joined "' + list.name + '"' })`
  (line 1685) — a **toast**, driven by the real joined list's `name`,
  immediately after closing the sheet.
- No undo affordance — joining a shared list has no undo path in the
  prototype (unlike, e.g., deleting an item).
- No haptics-equivalent cues observed.
- **Translation decision**: this component itself does not fire the toast
  or know about `AppServices`'/`FoodManagerToast`'s API — same
  caller-owned precedent as `FmShareListSheet.generateCode`/
  `FmCollaboratorsSheet.onRemovePerson`. `join_household_sheet.dart` (the
  page-level wrapper, outside `lib/design/`) remains responsible for
  showing the "Joined ..." toast and closing the sheet, exactly as the
  pre-existing page's own service wiring already does (its `showToast`
  call sits in `settings_page.dart`/`AppServices`, unaffected by this
  component's introduction — see FR-010, "only `lib/pages/` and
  `main.dart` theming change").

## 8. Composition

- Composes the shared `FmBottomSheet` shell (`bottom_sheet_shell.dart`)
  for the drag handle / drag-to-dismiss / card chrome, same as
  `FmShareListSheet`/`FmCollaboratorsSheet`/`FmListActionsSheet`.
- Leaves the shell's `onDone` null and renders its own title+Done header
  row instead — same reasoning as every other sheet built so far: the
  shell's fixed Done-only slot doesn't offer a title *and* a Done link on
  one row (extraction precedent: `ShareListSheet.md` §8,
  `CollaboratorsSheet.md` §1/§8).
- Does not compose any other design-system component (no nested
  sheets/toasts/steppers) — the error text and Join button are this
  component's own content, not `FmToast`/`FmConfirmDialog`/etc.

## Translation decisions summary

1. Digit boxes are built with 5 `TextEditingController`s + 5 `FocusNode`s
   (one pair per box) rather than a single hidden input, so Flutter's
   native `TextField` per-box maxLength/keyboard/focus semantics do the
   auto-advance/backspace/paste work the prototype's manual DOM
   `document.getElementById('joinbox-'+i).focus()` calls do by hand — a
   direct, idiomatic Flutter port of the same behavior, not a deviation.
2. Paste is intercepted at the `TextField` level via each box's
   `TextEditingController` listener detecting a multi-character value
   (Flutter has no native onPaste event; a value going from 0-1 chars to
   2+ chars in one change is the paste signal) — ports the "paste anywhere
   in the row fills all 5 boxes" behavior (§3) without a native paste
   hook, which Flutter's `TextField` doesn't expose directly.
3. Error text reused for the 3 real service failure reasons
   (`notFound`/`alreadyRedeemed`/`expired`), extending the prototype's
   single local-validation message to the real async failure surface — see
   §2 Gap.
4. Loading state (spinner in Join button, boxes disabled while submitting)
   added because the real join is an async network call, unlike the
   prototype's synchronous fake one — see §2.
5. Success confirmation text kept in-sheet briefly (matches the
   pre-existing page) rather than the prototype's instant-close-then-toast,
   since the caller (not this component) decides when to actually pop the
   sheet — see §2/§7.
6. No per-box red/error border exists to port (§2) — error is text-only,
   exactly matching the one error state the prototype does show.
