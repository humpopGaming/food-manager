# Extraction: List Actions Sheet

Source: `Food Manager.dc.html` (mirrored at
`specs/008-design-system-component-library/design-source/Food Manager.dc.html`),
the "LIST ACTIONS SHEET (double-tap a list)" block (~lines 444-511), its
`listActionsSheetStyle`/`listActionsBackdropStyle` derivation (~lines
2059-2087), and handlers `openListActions`/`closeListActions`/
`onListActionsDragDown|Move|Up|Cancel`/`onListActionsDone`/
`openDuplicateOptions`/`backFromDuplicateOptions`/`duplicateList`/
`deleteList`/`leaveListFromActions`/`shareFromListActions`/
`openVoiceFromListActions` (~lines 1545-1636), plus the paired "CONFIRM
DELETE LIST" / "CONFIRM LEAVE LIST" dialogs (~lines 513-539). Also read:
`components/overlays/BottomSheet.{jsx,prompt.md}` (shared shell),
`components/settings/SettingsRow.{jsx,prompt.md}` (row primitive
inspiration). Read 2026-08-15.

## 1. Anatomy & layout

Triggered by double-tapping a list row on Lists Home (`listRowTap`'s 300ms
double-tap window — see `ListsHome.md`/`FmListRow`'s `onDoubleTap`).

Sheet chrome (shared shell, `#1e2329` surface, `1px solid #2b3139` top
border, `16px` top corners, `0 -18px 40px rgba(0,0,0,.5)` shadow):
- Drag handle: `36x4px`, `2px` radius, `#3a4048` — draggable region.
- Below the handle, exactly one of two mutually-exclusive panels renders
  (`showListActionsMain = !duplicateOptionsOpen`):

**Main panel** (`showListActionsMain`):
1. Header row, flex-end: "Done" text link (`--fm-green`, 15px/w700),
   padding `4px 20px 14px`.
2. Name field: bordered input (`maxlength=20`, placeholder "List name"),
   padding `0 20px 8px` around it.
3. Action rows, padding `14px 20px 28px` around the column, each row
   `14px 4px` padding, `border-top:1px solid #2b3139` (so the first row
   after the input also gets a rule — no row is border-free), icon (20x20,
   stroke 1.8, `#9aa3af` neutral / `#f6465d` danger) + 12px gap + label
   (15px/w600, `#eaecef` neutral / `#f6465d` danger):
   - "Share list" (share-nodes icon) — owner only.
   - "Duplicate list" (copy icon) — always present, opens sub-panel.
   - "Delete list" (trash icon, danger) — owner only.
   - "Leave list" (door-exit icon, danger) — non-owner only.
   - "Voice assistance" (mic icon) — owner only.

**Duplicate sub-panel** (`duplicateOptionsOpen`):
1. Header row, `4px 20px 14px`, gap 10px: back-chevron (`<`, `#9aa3af`,
   20x20) + "Duplicate list" title (16px/w700/white).
2. Four option rows, padding `0 20px 24px` around the column, each row
   `16px 4px`, `border-top:1px solid #2b3139`, flex space-between: label
   (15px/w600/`#eaecef`) + trailing chevron (`>`, 18x18, `#5a6270`):
   "Whole list" / "Unpurchased items" / "Purchased items" / "Empty list".

Confirm dialogs (separate overlays, NOT part of this sheet, triggered
after it closes — see §8): "Are you sure?" (17px/w700/white) + body copy
+ Cancel/danger-action button pair, `300px` max width, `14px` radius,
`22px 20px` padding. Delete's body: "This list and its items will be
deleted." / button "Delete". Leave's body: "You'll lose access to this
shared list." / button "Leave". Both red (`#f6465d`) confirm buttons,
`44px` height, `8px` radius.

## 2. Visual states

- Closed / open (backdrop `rgba(0,0,0,0)` → `rgba(0,0,0,.55)`, sheet
  translated fully off-screen → `0`).
- Main panel vs. duplicate sub-panel (mutually exclusive, see §1).
- Owner vs. non-owner row visibility (see §5).
- Dragging (handle pressed, sheet tracks the pointer with no transition)
  vs. settling (transition applied).
- No disabled/error/empty state observed for this component beyond the
  rename field's own validation (empty name — see `ListActionsSheet`'s
  pre-existing `_error` text in the current app implementation, which has
  no prototype counterpart to trace since the prototype's
  `onListActionsDone` silently no-ops on an empty trimmed name rather than
  showing an error — flagged, existing Flutter behavior preserved as the
  superior UX per FR-010's "presentation-layer swap only" — not a
  regression to remove).

## 3. Gestures

- Tap a row → its action.
- Tap backdrop → close sheet (`onListActionsBackdropClick`/
  `closeListActions`), same for confirm-dialog backdrops.
- Drag (handle only, `onPointerDown/Move/Up/Cancel` on the handle's flex
  row, not the whole sheet): `dy = clientY - startY`, clamped to `>= 0`
  (upward drag has no effect — cannot drag past fully open). While
  dragging, `transition: none` (tracks 1:1 with the pointer). On release:
  `dy > 80` → dismiss (`closeListActions`); otherwise snap back to `dy=0`
  with the settle transition (see §6). Pointer-cancel resets `dy=0`
  immediately, no dismiss.
- No swipe/long-press on this component itself (that's the row's own
  gesture, handled by `FmListRow`).

## 4. Drag & drop semantics

None observed — this component has no drag-and-drop, only the
drag-to-dismiss gesture in §3.

## 5. Data behavior

Visibility of Share/Delete/Leave/Voice-assistance is derived from
`(lists.find(id) || {}).owner`: prototype's `list.owner` is truthy when
*this device received the list from someone else* (i.e. the field really
means "owned by someone else", matching this Flutter app's own
`ShoppingList.ownerDeviceId`/`isOwnedByDevice(deviceId)` model — the field
is misleadingly named `owner` in the prototype for what is actually "not
owned by me"):

| Row | Shown when |
|---|---|
| Share list | `!list.owner` (I am the owner) |
| Duplicate list | always |
| Delete list | `!list.owner` (I am the owner) |
| Leave list | `!!list.owner` (someone else owns it, I'm a member) |
| Voice assistance | `!list.owner` (I am the owner) |

This maps 1:1 onto the existing Flutter `isOwner` boolean
(`list.isOwnedByDevice(deviceId)`, already computed and passed by
`lists_home_page.dart`): `isOwner == true` ⇒ show Share/Delete/Voice, hide
Leave; `isOwner == false` ⇒ show Leave, hide Share/Delete/Voice. Duplicate
is unconditional either way — duplication never touches ownership
(existing `ListRepository.duplicate` doc comment, Acceptance Scenario 4).

Duplicate's four modes filter `list.items` by `isPurchased`
(whole/unpurchased/purchased/empty→none), copy them onto a brand-new list
named `"<name> copy"`, inserted immediately after the source in display
order. This is exactly `ListRepository.duplicate(listId, DuplicateListMode
mode)` in the existing Flutter code — unchanged by this component.

Rename commits the trimmed field value onto the list's `name` — exactly
`ListRepository.rename`, unchanged.

## 6. Motion

- Open/close sheet transform: `transition: transform .28s
  cubic-bezier(.22,.9,.32,1)` — suppressed (`none`) while actively
  dragging (§3).
- Backdrop fade: `transition: background .25s ease`.
- Close is actually two-staged in the prototype: `listActionsOpen: false`
  (triggers the 280ms slide-out) then a **separate** `setTimeout(..., 260)`
  unmounts the sheet (`listActionsId: null`) — i.e. the unmount is timed
  to roughly match the slide-out finishing, not driven by an
  animation-end event. Flutter's `showModalBottomSheet` route already
  handles this pairing natively (the route's own reverse transition
  finishes before the route is popped from the navigator), so no bespoke
  timer is needed — translation decision, see `bottom_sheet_shell.dart`.
- Drag-to-dismiss threshold: `80px` (logical pixels — no `px`→`dp` scaling
  concern since both are already density-independent units).

## 7. Feedback loops

- Duplicate: closes the sheet, then `showToast({kind:'info', text: 'List
  duplicated'})` — existing Flutter behavior has no toast here yet
  (flagged; out of scope for this presentation-layer swap, since FR-010
  forbids touching domain/toast wiring not already present — the
  existing `_load()` call after `showListActionsSheet` returns is the
  current app's only post-action feedback).
- Delete (via sheet → confirm dialog → confirm): closes the sheet, then
  `showToast({kind:'undo', scope:'list', list, index})` — matches the
  existing Flutter app's real undo-toast behavior on `ListsHomePage`
  already (`_deleteList`), unchanged by this component.
- Leave (via sheet → confirm dialog → confirm): closes the sheet, then
  `showToast({kind:'info', text: 'Left "<name>"'})` — **no Flutter
  equivalent exists yet** (see §8 gap).
- No haptics observed in the prototype for this component (`navigator.
  vibrate` appears only in the list-reorder drag handler, not here).

## 8. Composition

- Built on the shared `FmBottomSheet` shell (`overlays/
  bottom_sheet_shell.dart`) for drag-handle, drag-to-dismiss, and (for the
  main panel only) the "Done" link — the duplicate sub-panel replaces
  Done with its own back-header, so `FmBottomSheet.onDone` is left null
  and `FmListActionsSheet` renders its own header row per panel instead of
  relying on the shell's fixed Done slot (translation decision — the
  shell's Done slot fits simpler single-panel sheets like Share/Edit; this
  sheet's two-panel structure needs a panel-owned header).
- Rename: same list as the trigger, commits directly via the injected
  rename callback then closes (unchanged from current Flutter behavior).
- Share: **not** built here — selecting "Share list" pops the sheet with
  an action signal; the caller (existing `showListActionsSheet` wrapper in
  `lib/pages/list_actions_sheet.dart`) opens the separate `ShareListSheet`
  afterward, unchanged.
- Duplicate: **is** built here as a nested sub-panel (not a separate
  route/sheet) per this task's brief — selecting a mode invokes the
  injected duplicate callback directly and closes the whole sheet, rather
  than (as the current Flutter code does today) popping a `'duplicate'`
  signal that the caller uses to push a second, separate
  `DuplicateListSheet` route. This is the one real behavior change in this
  swap (see the top-level report's translation decisions) — the resulting
  `ListRepository.duplicate` call and its arguments are identical either
  way.
- Delete/Leave: pop action signals (`'delete'`/`'leave'`); the caller
  shows its own confirm dialog (§1's "Are you sure?" pair) before invoking
  the actual delete/leave service call — delete already exists this way in
  `lib/pages/list_actions_sheet.dart`; leave is new (gap, see below).
- Voice assistance: preserved exactly as the current Flutter
  implementation already does it — a single row whose label/action toggles
  between "Set as Alexa voice list" / "Unlink Alexa voice list" based on
  `isDesignatedVoiceList`, executing directly (no further navigation).
  This is a deliberate divergence from the prototype, where "Voice
  assistance" instead navigates to a separate, larger voice-settings
  sheet (`voiceSheetOpen`) — out of scope for this component (building
  that separate sheet is not part of this task), so the existing,
  already-shipped one-row toggle behavior is preserved unchanged rather
  than rebuilt to match the prototype's fuller flow. Flagged for owner
  confirmation.

## Gaps / NEEDS CLARIFICATION

1. **Leave list has no backend yet.** `ListRepository`/`InviteService`
   expose no "leave this shared list" operation (`isOwnedByDevice` can
   already be `false` for a redeemed/joined list, so the *state* exists,
   but no mutation removes local membership). `FmListActionsSheet` and the
   `showListActionsSheet` wrapper both support a `leave` callback as
   **optional** (defaulting to `null` ⇒ row hidden), so the component is
   design-complete and ready, but no caller currently supplies it —
   `lists_home_page.dart` is unchanged and continues to pass no `leave`,
   so no new behavior ships from this swap. A future story wires the real
   leave call.
2. **Duplicate becoming a nested sub-panel is a real flow change** (not
   just a visual reskin) from today's separate-route
   `DuplicateListSheet` — see §8. Flagging for owner sign-off since FR-010
   frames this migration as presentation-only, but the *shape* of the
   duplicate interaction (nested vs. routed) is changing even though the
   underlying `ListRepository.duplicate` call is not.
3. **No screenshot available locally** to verify the exact sheet width/
   letter-spacing rendering on a real Android density — flagged per the
   design-source README; the `.dc.html` CSS values above are unambiguous
   enough that this isn't believed to block implementation.
