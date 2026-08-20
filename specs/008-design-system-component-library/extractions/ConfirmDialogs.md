# Extraction Spec: Confirm Dialogs

**Source**: Claude Design project `766524e8-d2c7-4bfd-afa8-538a20382724`,
`Food Manager.dc.html`'s `CONFIRM DELETE LIST` (lines 513-525), `CONFIRM
LEAVE LIST` (527-539), and `CONFIRM REMOVE PERSON` (721-733) blocks, plus
their state/handlers (`confirmDeleteId`/`cancelDeleteList`/
`confirmDeleteList`, `confirmLeaveId`/`cancelLeaveList`/`confirmLeaveList`,
`confirmRemovePersonId`/`cancelRemovePerson`/`confirmRemovePerson`) and the
toast system (`showToast`, `handleToast`, lines ~1022-1051, 1865-1896). No
`components/overlays/` `.prompt.md` exists for this element — it has no
dedicated entry in the design project's `components/` inventory, so this
extraction is derived directly from the prototype per spec.md FR-005's "no
`components/` entry" fallback and flagged for owner confirmation. Read
2026-08-15.

## 1. Anatomy & layout

All three confirm dialogs (delete list, leave list, remove person) share
**one identical visual shape** — only title/body/confirm-label copy differ.
Confirmed by comparing all three blocks: identical inline styles for
backdrop, card, title, body, and both buttons, byte-for-byte except text
content and (for remove person) `z-index:300` vs `280` for the other two —
the z-index difference is because Remove Person is presented from within
the already-open Collaborators sheet (`z-index:280`) and must stack above
it; not a visual/behavioral difference in the dialog itself.

- **Backdrop**: `position:absolute;inset:0;background:rgba(0,0,0,0.55)`,
  flex-centered, `padding:24px`. Tapping the backdrop cancels (`onClick` on
  the backdrop div calls the cancel handler; the card itself calls
  `stopClickPropagation` to not bubble the click to the backdrop).
- **Card**: `width:100%;max-width:300px`, `background:#1e2329`
  (`surfaceCard`), `border:1px solid #2b3139` (`border`),
  `border-radius:14px`, `padding:22px 20px`,
  `box-shadow:0 18px 40px rgba(0,0,0,.6)`.
- **Title**: `font-size:17px;font-weight:700;color:#fff` (`textHi`),
  `margin-bottom:8px`. Copy: "Are you sure?" (delete list, leave list) /
  "Remove this person?" (remove person) — the only one of the three with
  bespoke title copy.
- **Body**: `font-size:14px;line-height:1.5;color:#9aa3af`
  (`textSecondary`), `margin-bottom:20px`. Copy: "This list and its items
  will be deleted." (delete) / "You'll lose access to this shared list."
  (leave) / "They'll lose access to this shopping list." (remove person).
- **Button row**: `display:flex;gap:10px`, two buttons, each `flex:1`.
  - **Cancel**: `height:44px;border-radius:8px;border:1px solid
    #2b3139;background:transparent;color:#eaecef` (`textPrimary`),
    `font-weight:600;font-size:14px`. Label always "Cancel".
  - **Confirm**: `height:44px;border-radius:8px;border:none;
    background:#f6465d` (`red`), `color:#fff` (`textHi`),
    `font-weight:700;font-size:14px`. Label: "Delete" / "Leave" / "Remove".

**Radius discrepancy flagged**: `tokens/spacing.css` labels `--fm-radius-md`
(8px) "confirm dialogs, share-code box", which reads as if it names the
*card's* corner radius. It doesn't — the card is actually `14px` (matches
`--fm-radius-lg`'s value, "quantity steppers", but isn't literally sourced
from that token either; it's a standalone inline value). The 8px token is
what the dialog's own *buttons* use. Ported as two separate tokens,
`FmRadius.dialog` (14, card) and `FmRadius.dialogButton` (8, buttons) in
`lib/design/tokens/shape.dart`, both sourced to the prototype's literal
inline styles rather than trusting the CSS comment. Flagged for owner
confirmation that the spacing.css comment is stale.

**All three confirms use the same red (`danger`) button treatment** — there
is no non-danger example anywhere in the prototype to trace a "default"
confirm color from. `FmConfirmDialog`'s non-danger styling (`danger:
false`) is therefore a derived/invented value, not sourced: it uses
`colors.green` (the app's existing primary-action color, e.g. the
`FmBottomSheet`/`FmListActionsSheet` "Done" link) for the confirm button
background, white confirm text, and the same weight/radius as the danger
variant. Flagged for owner confirmation — no prototype default-confirm
dialog was found to verify against.

## 2. Visual states

- Default (as above) — the only state; no error/empty/disabled treatment
  exists in the prototype's markup for these dialogs (no loading/disabled
  state on the buttons; the prototype's own `confirmDeleteList` etc. are
  synchronous JS, no async wait).
- Danger vs. non-danger confirm button (red vs. `colors.green`, see above —
  non-danger is a derived value).

## 3. Gestures

- Tap **Cancel** → dismiss, no mutation.
- Tap **Confirm** (Delete/Leave/Remove) → dismiss AND perform the mutation
  (see §5).
- Tap the **backdrop** (outside the card) → same as Cancel (dismiss, no
  mutation). Tapping the card itself does not bubble to the backdrop
  (`stopClickPropagation`).
- No swipe/drag/long-press affordance on any of the three.

## 4. Drag & drop semantics

None observed in prototype — these are static modal dialogs, not
draggable/reorderable.

## 5. Data behavior

- **Delete list** (`confirmDeleteList`, line ~1439): removes the list from
  `state.lists` immediately (synchronous), clears `activeListId` if it was
  the deleted list, closes the dialog, **and fires an `undo` toast**
  (`showToast({ kind: 'undo', scope: 'list', list, index: idx })`) — see
  §7. This is the one dialog of the three with an undo path.
- **Leave list** (`confirmLeaveList`, line ~1426): removes the list from
  `state.lists` immediately, clears `activeListId` if applicable, closes
  the dialog, and fires an **`info` toast** (`'Left "' + list.name + '"'`)
  — **no undo affordance**. Genuinely asymmetric with delete, confirmed by
  reading the JS: `confirmLeaveList` never calls `showToast` with
  `kind:'undo'`.
- **Remove person** (`confirmRemovePerson`, line ~1753): filters the person
  out of the target list's `sharedWith` array, closes the dialog. **No
  toast at all** — `confirmRemovePerson` never calls `showToast`. Also
  asymmetric with both list dialogs.

Both "delete list" and "leave list" trigger from two entry points in the
prototype (a context menu — `askDeleteList`/`askLeaveListFromMenu` — and
the List Actions Sheet's `deleteList`/`leaveListFromActions`), but the
confirm dialog itself is identical regardless of entry point; the existing
Flutter app already only exposes the List Actions Sheet path plus (for
delete) the shopping-list screen's own header action.

## 6. Motion

No dedicated open/close transition on the confirm dialogs themselves in the
prototype's CSS (no matching `@keyframes` block, unlike `mbToastIn` for
toasts or the sheets' `.28s cubic-bezier` transform). Flutter's default
`showDialog` fade/scale transition (Material's standard dialog transition)
is used as-is — flagged as an intentional gap-fill, not a literal port,
since the prototype defines no motion to match.

## 7. Feedback loops — the delete-with-undo-toast flow

This is the behavior this component's API must support, even though the
Toast widget itself (`feedback/Toast`) is a separate, not-yet-built
inventory item:

- **Delete list → undo toast**: on confirm, the prototype deletes
  immediately, then shows a green (`#1FD07A`) toast reading `"<name>
  deleted"` with an "UNDO" action and a 4-second auto-dismiss progress bar
  (`animation: mbShrink 4s linear forwards`). Tapping the toast
  (`handleToast`) re-inserts the list at its original index
  (`t.kind === 'undo' && t.scope === 'list'` branch, line ~1033-1039) —
  full undo, not just a re-open.
- **Leave list → info toast, no undo**: green checkmark info toast reading
  `Left "<name>"`, 2.6s auto-dismiss, no action/undo.
- **Remove person → no toast**: nothing fires.

**Composition contract**: `FmConfirmDialog` does NOT know about toasts —
its `onConfirm: VoidCallback` is invoked synchronously when the user taps
the confirm button, then the dialog pops itself. This mirrors exactly how
the pre-existing `lib/pages/list_actions_sheet.dart` and
`lib/pages/shopping_list_page.dart` call sites already work: `await
showFmConfirmDialog(...)` returns a `bool`; the **caller** (not the dialog)
performs the delete/leave/remove call and then decides whether to show a
toast, exactly as `ShoppingListPage`'s existing item-delete-undo flow
already does with `ScaffoldMessenger`/`SnackBar`. When `feedback/Toast` is
built, wiring `showFmConfirmDialog` → `await delete()` →
`showFmToast(kind: undo, ...)` at the call site requires no change to
`FmConfirmDialog` itself — the callback boundary already supports it.

## 8. Composition

- `FmConfirmDialog` is a leaf overlay — it does not compose `FmBottomSheet`
  or any other library component. It is presented via `showFmConfirmDialog`
  (a `showDialog` wrapper), parallel to how `showFmBottomSheet` wraps
  `showModalBottomSheet`.
- It is **triggered by** other components/pages (List Actions Sheet's
  Delete/Leave rows, the shopping-list screen's header Delete action, and —
  once built — a Collaborators sheet's per-person Remove row) but does not
  itself trigger any other library component. It sits upstream of the
  not-yet-built `feedback/Toast` in the interaction chain (§7).
- **Remove person has no existing call site yet**: no Collaborators/shared-
  people UI exists anywhere in `lib/pages/` today (confirmed by grep — only
  the invite/share sheet exists, which lists nothing to remove). Per
  spec.md's "don't invent new UI" guidance, no such UI is added here.
  `FmConfirmDialog` is generic enough (parameterized title/body/labels) to
  serve that dialog unmodified whenever the Collaborators sheet is built.

## Translation decisions summary

1. One generic `FmConfirmDialog(title, body, confirmLabel, cancelLabel,
   danger, onConfirm)` widget + `showFmConfirmDialog()` helper, not three
   (or four) separate hardcoded dialogs — confirmed safe by the anatomy
   diff in §1 (byte-identical styling across all three prototype
   instances).
2. `FmRadius.dialog` (14, card) and `FmRadius.dialogButton` (8, buttons)
   added as two new tokens; the `tokens/spacing.css` comment mislabeling
   `--fm-radius-md` as the dialog's own radius is flagged as likely stale
   (see §1).
3. `FmShadow.dialog` and `FmShadow.dialogBarrier` (backdrop color) added,
   sourced to the confirm dialogs' identical inline `box-shadow`/backdrop
   values.
4. Non-danger (`danger: false`) confirm-button color uses `colors.green` —
   a derived value, not sourced (no non-danger example in the prototype).
   Flagged for owner confirmation.
5. No custom open/close motion is implemented — the prototype defines none
   for these dialogs; Flutter's default `showDialog` transition is used.
6. `onConfirm` is a plain synchronous `VoidCallback`, matching the
   prototype's own synchronous confirm handlers — async delete/leave/remove
   calls happen in the **caller**, after `showFmConfirmDialog` resolves
   `true`, exactly mirroring the pre-existing `lib/pages/*.dart` call
   sites' own `await showDialog<bool>(...); if (confirmed == true) { await
   delete(); }` pattern. This is also the composition point for a future
   toast trigger (§7).
