# Extraction Spec: Settings screen

**Status**: Draft — presented for owner approval per FR-005b/FR-005a. Covers `FmSettingsRow`
(row primitive) and `FmSettingsGroup` (eyebrow + card wrapper), and how the Settings screen
composes them: version row, accept-shared-list row, delete-after row, row-size row, and the
voice-assistance (Alexa) entry chain. The destination pickers/sheets these rows trigger (the
checked-items-delay picker, the list-item-size picker, and the voice-assistance detail page) are
a SEPARATE, not-yet-built inventory item ("Picker sheets + voice assistance") — out of scope
here; this extraction documents the trigger contract only.

**Source read**: `Food Manager.dc.html`'s `showSettings` block (lines ~77-118) and
`itemSizeOptions` row-model builder (lines ~1911-1913); `components/settings/SettingsRow.jsx` and
`.prompt.md` (mirrored). Also read `Food Manager.dc.html`'s `showVoiceDetail` block (lines
~120-148, reached via `openVoiceFromListActions`/`openVoiceFromContextMenu`) to confirm: the
prototype's voice-assistance entry point lives on a per-LIST action menu / global hamburger menu,
**not** on the Settings tab screen at all — see §8. Read 2026-08-15.

---

## 1. Anatomy & layout

- **`FmSettingsRow`**: `padding: 16px` on all four sides (uniform — not split X/Y like `ItemRow`;
  confirmed against both the prototype's own settings rows AND `SettingsRow.jsx`, which agree on
  `'16px 16px'`; the picker-sheet's own OWN rows use `15px 16px` per `itemSizeOptions`, but that
  sheet is out of scope). `label` on the left (`15px`, `w500`/`w600` if selected, `colors.
  textPrimary`/`colors.red` if danger). One of three mutually-exclusive trailing shapes:
  1. **Checkmark** (`selected`) — `20x20` SVG, `M20 6L9 17l-5-5`, `stroke-width:2.6`,
     `stroke:colors.green`, no fill behind it.
  2. **Mono value** (`value`) — `JetBrains Mono`, `14px`/`w600`, `colors.yellow`, tabular figures
     (the "Version" row: `{{ appVersion }}`).
  3. **Muted text + chevron** (`trailingText`/`chevron`) — `14px` muted label (e.g.
     `selectedDeleteLabel`), `gap:8px`, then an `18x18` chevron (`M9 18l6-6-6-6`,
     `stroke-width:1.8`, `colors.textMuted`). Either half can appear alone (chevron-only for
     "Accept shared list"; text-only, no chevron, for a plain read-only info row like "Signed in
     as").
- **`FmSettingsGroup`**: uppercase eyebrow (`12px`/`w700`/`1.2px` tracking, `colors.textMuted`,
  `margin: 0 0 12px 2px`), optional description line (`13px`/`w400`/`line-height:1.5`, not
  prototype-sourced — see §1 note below), then a `colors.surfaceCard` block bordered
  `1px colors.border`, `border-radius: 0`, with a `1px colors.border` divider between rows (none
  before the first row). `margin-bottom: 28px` before the next group. Screen-level scroll padding:
  `20px 16px 28px` (T/X/B), matching the pre-migration page's own `_settingsList()`.
- **Note — description not in the prototype**: `Food Manager.dc.html`'s Settings block has no
  description text under any eyebrow; the pre-migration page's own three description strings
  ("Join a list someone else has shared with you...", "Checked items are automatically deleted
  after this time.", "Controls the row size of shopping list and category items.") predate spec
  008 and are kept as an optional `FmSettingsGroup.description` slot (additive UX copy, not
  contradicted by the prototype) — flagged, not silently invented as prototype-traced.

## 2. Visual states

- **Default** (unselected, no danger): `textPrimary`/`w500` label, no special background.
- **Selected** (picker-option row): `textPrimary`/`w600` label + green checkmark. Not used
  anywhere in THIS screen's own rows (only inside the not-yet-built picker sheets) EXCEPT for the
  pre-migration page's existing inline auto-delete/item-size option lists — see §5/§8 for why
  those stay inline rather than moving into a picker sheet.
- **Danger**: red label, no other rows in the Settings screen currently use it (`Food Manager.
  dc.html`'s only destructive row, "Delete list", lives on the separate list-actions sheet) —
  supported for contract-completeness per `SettingsRow.jsx`, not exercised on this screen.
- **Read-only value**: no `onTap`, mono/tabular yellow value, no chevron (the "Version" row).
- **Disabled/locked**: none observed in prototype — no row on this screen is ever shown disabled;
  the closest analogue (Alexa sign-in/disconnect while a network call is in flight) uses a `busy`
  flag that simply no-ops `onTap` rather than restyling the row (see §5, preserved from the
  pre-migration page).
- **Empty**: none observed in prototype — every group always renders at least one row.

## 3. Gestures

- **Tap** — the only gesture. Fires `onTap` for a navigational/action row, or a per-option
  `onTap` for a selectable row. No long-press, swipe, or drag anywhere on this screen.

## 4. Drag & drop semantics

None observed in prototype — the Settings screen has no reorderable content.

## 5. Data behavior

- **Version**: read from `PackageInfo.fromPlatform()` (unchanged — `SettingsPage._load()`).
- **Accept shared list**: tapping opens `showJoinHouseholdSheet` (already-migrated
  `FmJoinSharedListSheet` via `InviteService.redeemInvite`, spec 008 prior piece) — untouched,
  this piece only restyles the trigger row. **Correction to the pre-migration page**: it rendered
  this row as a plain unselected `_SelectableRow` (label "Join via code", no visual affordance
  that it opens anything). The prototype's own row shows a right chevron and the label "Accept
  shared list" — both corrected here (label text is copy-only, no behavior change; the chevron is
  new visual affordance for an already-existing tap target).
- **Delete after (checked-items auto-delete)** / **Row size (list-item-size)**: `SettingsService.
  getAutoDeleteMinutes/setAutoDeleteMinutes` and `getListItemSize/setListItemSize` — unchanged.
  **Structural gap, deliberately not closed here**: the prototype's Settings screen shows ONE row
  per setting ("Delete after" / "Row size", each with its current value + chevron), and the actual
  list of pickable options only appears on a SEPARATE sheet reached by tapping that row. The
  pre-migration page instead renders the full list of options inline, directly in the Settings
  screen, with the currently-selected one checkmarked — there was never a separate sheet to begin
  with. Converting to the prototype's single-row-plus-chevron shape would require building that
  destination sheet, which is explicitly a different, not-yet-built inventory item ("Picker sheets
  + voice assistance"). Per this piece's brief ("this piece only needs the Settings screen's own
  row that triggers it, not the picker itself" / "trigger callbacks should stay wired to whatever
  currently opens them, even if that's still ad hoc UI for now"), the CURRENT trigger mechanism —
  tapping an inline option row directly selects it — is preserved exactly, just re-skinned with
  `FmSettingsRow(selected: ...)` rows grouped in an `FmSettingsGroup`, rather than collapsed into a
  single row that would point at a sheet that doesn't exist yet. Flagged as a fidelity gap against
  the prototype's own navigation model, not a silent omission.
- **Voice assistance (Alexa) section**: `GoogleSignInService`/`HouseholdRepository` calls
  (`signIn`/`signOut`/`fetchVoiceLinkStatus`/`disconnectAlexa`) — unchanged, see §8.

## 6. Motion

None observed in prototype for this screen — no transitions on any Settings row (the picker
sheets and voice-assistance page, out of scope, may have their own; not extracted here).

## 7. Feedback loops

None observed in prototype for Settings rows themselves. The pre-migration page's Alexa section
shows a `SnackBar` on auth failure (`_friendlyAuthErrorMessage`) — untouched, out of this
component's scope (a page-level concern, not `FmSettingsRow`/`FmSettingsGroup`).

## 8. Composition — voice-assistance entry chain

**Confirmed**: `Food Manager.dc.html`'s Settings screen (`showSettings`) has NO voice-assistance
row at all. The prototype's "Voice assistance" entry point (`openVoiceFromListActions`/
`openVoiceFromContextMenu`, opening the separate `showVoiceDetail` "Amazon Alexa" page) is reached
from a per-list action sheet or the global hamburger context menu — a different screen, unrelated
to the Settings tab.

The shipped Flutter app (spec 007, predates spec 008's design rollout) instead builds its own
"ALEXA" section directly into `SettingsPage` (Google sign-in, signed-in email, designated voice
list, disconnect, sign out) — a real, already-functioning feature with no prototype counterpart to
trace. Treated the same way `CollaboratorsSheet`/`FmCategoryHeader` handled "no `components/`
entry" elements: derived from the existing implementation, flagged rather than invented, kept
functionally identical. Rebuilt with `FmSettingsRow`/`FmSettingsGroup`:
- Not signed in → one row, `label: 'Sign in with Google'`, `chevron: true`, `onTap: _signIn`
  (no-op while `_alexaBusy`).
- Signed in → `label: 'Signed in as'`, `trailingText: account.email` (no chevron — a plain info
  row, not a navigation trigger); `label: 'Voice list'`, `trailingText: designatedListName` when a
  list is designated, else a plain muted instructional line (kept as free text, not a row — no
  label pairs with it in the original); `label: 'Disconnect Alexa'` (chevron-less action row,
  shown only when `alexaLinked`); `label: 'Sign out'` (chevron-less action row).

This is the screen's own "entry chain" into voice assistance — the actual link-management/
how-to-use detail page it may eventually lead to remains out of scope (separate inventory item),
same as the checked-items/list-item-size pickers.
