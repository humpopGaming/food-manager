# Extraction Spec: Collaborators Sheet ("Shared with")

**Source**: Claude Design project `766524e8-d2c7-4bfd-afa8-538a20382724`,
`Food Manager.dc.html`'s `SHARED WITH SHEET` block (lines 580-609) plus its
state/handlers (`collabSheetId`/`openCollabSheet`/`closeCollabSheet`/
`onCollabBackdropClick`/`onCollabSheetDrag{Down,Move,Up,Cancel}`/
`collabPeopleView`/`askRemovePerson`, lines 1717-1766, 2093-2110) and the
`CONFIRM REMOVE PERSON` block (721-733, already fully extracted in
`ConfirmDialogs.md` — this document only covers what's new: the sheet that
hosts the remove trigger). No `components/` `.prompt.md` entry exists for
this element either (same "no inventory entry" fallback as
`ConfirmDialogs.md`). Read 2026-08-15.

## 1. Anatomy & layout

- **Backdrop**: identical shape to every other sheet's backdrop
  (`position:absolute;inset:0`, fades `rgba(0,0,0,0)` → `rgba(0,0,0,0.55)`
  over `.25s ease`, `display:flex;alignItems:flex-end`). `zIndex:240` —
  between List Actions (220) and Remove Person's own dialog (300), so the
  confirm dialog stacks correctly above this sheet.
- **Sheet card**: byte-identical shape to `FmShareListSheet`/
  `FmListActionsSheet` (`#1e2329` surfaceCard, top border `#2b3139`,
  `borderTopLeftRadius`/`borderTopRightRadius: 16px`,
  `boxShadow: 0 -18px 40px rgba(0,0,0,.6)`, `maxHeight:70%`,
  `overflowY:auto`, `transform: translateY(...)` driven by open/drag state,
  `.28s cubic-bezier(.2,.9,.25,1)` transition suppressed to `none` while
  dragging) — this is exactly `FmBottomSheet`'s shell, reused unmodified.
- **Drag handle**: same 36x4px pill, same handle-only drag-to-dismiss
  (`>80px` release closes), same shell behavior — no bespoke drag logic in
  this component, `FmBottomSheet` owns it entirely.
- **Header row**: `padding:4px 20px 6px`, `display:flex;
  justify-content:space-between;align-items:center`. Title "Shared with"
  (`font-size:18px;font-weight:700;color:#fff` / `textHi`) + a "Done" link
  (green, `editDoneTextStyle` — same style token every other sheet's Done
  link uses) that calls `closeCollabSheet`. Structurally identical to
  `FmShareListSheet`'s own title+Done row, so `FmBottomSheet.onDone` is
  **not** used here either — same reasoning as `ShareListSheet`/
  `ListActionsSheet`: the shell's fixed Done-only slot doesn't offer a
  title on the same row, so this component builds its own header and
  leaves `FmBottomSheet.onDone` null.
- **Person rows container**: `padding:0 12px 16px` wrapping a `sc-for` over
  `collabPeopleView`.
- **Person row** (`display:flex;align-items:center;gap:12px;
  padding:10px 8px;border-radius:10px`):
  - **Avatar**: `40x40`, `border-radius:9999px` (circle), `background:
    #0b0e11` (`canvas`), `border:1px solid #2b3139` (`border`),
    flex-centered, `color:#9aa3af` (`textSecondary`). Contains a single
    generic person glyph (`M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2` +
    `circle cx12 cy7 r4`, 24x24 viewBox, `stroke-width:1.8`,
    `stroke-linecap/linejoin:round`) sized `18x18`. **This is an
    icon-based placeholder, not an image or initials** — every person in
    the prototype's mock data (`sharedWith: [{id, name, email}, ...]`,
    confirmed by grep — no `avatarUrl`/`photo`/color field anywhere on the
    person shape) renders the identical glyph regardless of who they are.
    No per-person differentiation exists to trace (no color-by-initial, no
    avatar upload) — flagged as a genuine "there is nothing more specific
    to port" finding, not a gap.
  - **Name/email column**: `min-width:0;flex:1`. Name:
    `font-size:14px;font-weight:600;color:#eaecef` (`textPrimary`),
    single-line ellipsis. Email: `font-size:12px;color:#707a8a`
    (`textMuted`), single-line ellipsis, directly below.
  - **Remove button**: `36x36`, transparent background, no border,
    `color:#707a8a` (`textMuted`). Icon is a trash-can glyph (`M3 6h18` +
    `M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2` + `M19 6l-1 14a2 2 0 0 1-2
    2H8a2 2 0 0 1-2-2L5 6`, 24x24 viewBox, `stroke-width:1.8`), sized
    `18x18`. Tapping it does **not** remove immediately — it calls
    `askRemovePerson(p)`, which opens the shared `CONFIRM REMOVE PERSON`
    dialog (already fully specified in `ConfirmDialogs.md`).

## 2. Visual states

- **Populated** (as above) — the only state the prototype's markup
  explicitly renders content for.
- **Empty while open, reached only by removing the last person**: the
  entry point that opens this sheet (`showCollabIcon`, the shopping-list
  top-nav collaborators icon — see §5/§8) only appears when
  `(activeList.sharedWith || []).length > 0`, so the sheet can never be
  **opened** on an already-empty list. But `confirmRemovePerson` does not
  close the sheet after removing a person (confirmed by reading the JS:
  it only clears `confirmRemovePersonId`, never touches `collabSheetId`)
  and `collabPeopleView` is recomputed live from `state.lists` on every
  render — so removing the *last* remaining person while the sheet is
  already open **is** reachable, and produces a sheet with the header
  row and an empty rows container (the `sc-for` yields nothing) and
  **no dedicated empty-state message, icon, or copy anywhere in the
  markup**. This is a genuine "the prototype does nothing special here"
  finding — implemented by simply rendering zero rows, not by inventing
  placeholder copy.
- No loading/error/disabled state anywhere in this sheet's markup (the
  person list is synchronous local state in the prototype).

## 3. Gestures

- Tap **Done** → `closeCollabSheet()` (dismiss).
- Tap the **backdrop** → same as Done (`onCollabBackdropClick` →
  `closeCollabSheet`). Card itself stops the click from bubbling
  (`stopClickPropagation`).
- Drag the **handle** down past 80px and release → dismiss (shell
  behavior, see §1).
- Tap a row's **remove button** → opens `CONFIRM REMOVE PERSON` (see
  `ConfirmDialogs.md`); the row itself is not tappable/no other gesture on
  a row.

## 4. Drag & drop semantics

None beyond the shared sheet's own handle-drag-to-dismiss (§1/§3). Person
rows are not reorderable, draggable, or swipeable.

## 5. Data behavior

- **What determines the person list**: `collabPeopleView` is derived
  directly from `(this.state.lists.find(l => l.id === s.collabSheetId) ||
  { sharedWith: [] }).sharedWith`, mapped to `{ id, name, email, onRemove
  }` — i.e. it's whichever list is currently open in the sheet's
  `sharedWith` array, live (not a snapshot taken at open time). Removing a
  person updates this list in place without re-opening the sheet.
- **Entry point / gating**: the shopping-list screen's top-nav
  collaborators icon only renders when `inList && listSubView === 'items'
  && activeList && (activeList.sharedWith || []).length > 0`
  (`showCollabIcon`, line 2093) — i.e. it's owner-and-viewer visible for
  any list currently shared with at least one person, not owner-only
  (the prototype's `sharedWith` field exists on any list that has invited
  people, regardless of who's looking at it). A second entry point exists
  on the lists-home row's "shared" badge (`openCollabFromRow`).
- **Remove**: `askRemovePerson(person)` → confirm dialog → on confirm,
  `confirmRemovePerson` filters `person.id` out of the target list's
  `sharedWith` array (line 1758) and clears `confirmRemovePersonId`. No
  other state changes.

## 6. Motion

- Sheet open/close/backdrop-fade/drag-snap-back: identical to every other
  sheet — no bespoke motion, all inherited from `FmBottomSheet` (see
  `bottom_sheet_shell.dart`'s own extraction trace).
- No per-row enter/exit animation when a person is removed — the
  prototype's `sc-for` re-renders synchronously with no transition on
  row removal. Flutter's `AnimatedList`/similar is **not** used here — a
  plain rebuilt `Column`/`ListView` matches the prototype's own abrupt
  removal.

## 7. Feedback loops

Per `ConfirmDialogs.md` §5/§7's explicit finding: **`confirmRemovePerson`
never calls `showToast`** — remove-person is the one of the three confirm
flows (delete list / leave list / remove person) with no toast at all, not
even a plain info toast. `FmCollaboratorsSheet` therefore fires nothing
after a successful remove beyond the row disappearing from the list —
confirmed intentional, not an oversight, by the asymmetry already
documented against the other two flows.

## 8. Composition

- `FmCollaboratorsSheet` composes `FmBottomSheet` (shell) exactly like
  `FmShareListSheet`/`FmListActionsSheet` — `onDone` left null, custom
  title+Done header built inside `child` (see §1).
- Each row's remove action triggers `showFmConfirmDialog` (not a bespoke
  dialog) — this is the "once built, Collaborators sheet's per-person
  Remove row" call site `ConfirmDialogs.md` §8 flagged as not yet
  existing; it now exists here, using `FmConfirmDialog` unmodified with
  `title: 'Remove this person?'`, `body: "They'll lose access to this
  shopping list."`, `confirmLabel: 'Remove'`.
- Per `ConfirmDialogs.md` §7's composition contract, `onConfirm` inside
  the confirm dialog only pops the dialog — the actual removal call is the
  **caller's** responsibility (i.e. `FmCollaboratorsSheet`'s own state
  update in response to the resolved `Future<bool>`), matching every
  other confirm-dialog call site in this design system.
- Does not itself trigger any other library component besides
  `FmConfirmDialog`.

## Translation decisions summary

1. `FmCollaboratorsSheet(people, onRemovePerson)` — a stateless list of a
   `FmCollaboratorPerson { id, name, email }` value type, plus a single
   `Future<void> Function(FmCollaboratorPerson person)` callback invoked
   only after the user confirms removal via `showFmConfirmDialog`
   (awaited so a real async removal can complete before the row is
   dropped from the caller-owned list — the prototype's own removal is
   synchronous, but this project's real service calls are not, matching
   `FmShareListSheet.generateCode`'s async-callback precedent). The
   widget owns nothing about *which* list is open or how `sharedWith` is
   persisted — that's the caller's (a future real page's) responsibility,
   mirroring how `FmShareListSheet` doesn't know about `InviteService`.
2. Avatar is a fixed generic person-glyph circle for every row — no
   per-person avatar/initials support was added, because none exists to
   port (§1). Add real per-person avatars only against an actual sourced
   design, not speculatively.
3. No dedicated empty-state widget/copy — an empty `people` list renders
   just the header with zero rows below, matching the prototype's own
   "nothing special" behavior when reached by removing the last person
   in-place (§2). Not gating render on `people.isEmpty` to hide the sheet
   entirely, since the prototype doesn't either (the sheet, once open,
   never auto-closes on empty).
4. Remove button re-uses no existing icon painter (no trash-can painter
   exists yet in this library) — one new `_TrashPainter` is added,
   private to this file, following the same `CustomPainter`-per-ported-SVG
   convention as `share_list_sheet.dart`'s icon painters. A new
   `_PersonPainter` is added the same way for the avatar glyph.
5. Header title+Done row is hand-built inside this widget's `child`
   (not `FmBottomSheet.onDone`) — same reasoning as `ShareListSheet`
   (§1/§8).
6. No new color/shape/motion tokens were needed — every value here reuses
   existing tokens (`FmColorScheme.canvas/border/textSecondary/
   textPrimary/textMuted`, `FmRadius.sheet`, `FmShadow.sheet`,
   `FmMotion.sheetOpen*`) already ported for other sheets/dialogs.

## Gaps flagged for owner confirmation

- No screenshot was available locally to verify the row's exact vertical
  rhythm/padding renders pixel-identically to the prototype — every value
  above is taken directly from the prototype's own inline styles (higher
  authority than a screenshot per spec.md's hierarchy), so this is a
  belt-and-suspenders flag rather than a real uncertainty: if a
  `*Spec.dc.html` visual-spec printout exists for this sheet, it was not
  fetched (not mirrored locally — see `design-source/README.md`) and
  could be requested from the orchestrating session if a discrepancy is
  ever suspected.
