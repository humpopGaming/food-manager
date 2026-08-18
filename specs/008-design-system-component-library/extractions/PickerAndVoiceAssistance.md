# Extraction Spec: Checked-items picker, list-item-size picker, voice assistance

**Status**: Draft — presented for owner approval per FR-005b/FR-005a. Covers four sub-pieces
left out of scope by `SettingsScreen.md` §5/§8: the checked-items auto-delete picker sheet, the
list-item-size picker sheet, the voice-assistance sheet, and the voice-assistant ("Amazon Alexa")
detail page.

**Source read**: `Food Manager.dc.html`'s `showSettings` block (lines ~77-118, the trigger rows),
`<!-- CHECKED ITEMS SHEET -->` (lines 638-664), `<!-- LIST ITEM SIZE SHEET -->` (lines 666-692),
`<!-- VOICE ASSISTANCE SHEET -->` (lines 694-719), `<!-- VOICE ASSISTANT DETAIL -->` (lines
120-148), and the `DELETE_OPTS`/`deleteOptions`/`ITEM_SIZE_OPTS`/`itemSizeOptions` row-model
builders (lines 1904-1914), plus `openCheckedSheet`/`closeCheckedSheet`/`openSizeSheet`/
`closeSizeSheet`/`setDeleteTime`/`setItemSize`/`openVoiceSheet`/`closeVoiceSheet`/
`openVoiceDetail`/`toggleAlexaEnabled` handlers (lines 1221-1227, 1673-1678). Also read
`lib/pages/settings_page.dart`, `lib/design/lists/list_actions_sheet.dart`,
`lib/pages/shopping_list_page.dart`, `lib/pages/lists_home_page.dart`, and
`ListActionsSheet.md` §8 (the prior piece's explicit note that building the voice-assistance
sheet was out of *its* scope). Read 2026-08-15.

**Headline finding, contradicting this piece's brief**: all four sub-pieces have a full,
unambiguous prototype trace — none needed to fall back to "preserve the existing app's ad hoc
implementation" the way `SettingsScreen.md` §8 did for the Alexa section's sign-in rows. The
brief's suggestion that the voice-assistance sheet/detail page might have "zero Alexa content"
in the prototype does not hold: `showVoiceDetail`/`checkedSheetOpenState`/`sizeSheetOpenState`/
`voiceSheetOpenState` are all fully specified blocks with real markup, styles, and state
transitions. **Prototype-traced: all four.** (Existing-app-preserved: none of the four *sheets*
themselves — but seeSection 5's Alexa status/toggle datawiring, which is necessarily reworked
against the real `GoogleSignInService`/`HouseholdRepository` surface since the prototype's
`alexaEnabled` is a fake local boolean with no real backend.)

---

## 1. Anatomy & layout

### 1a. Checked-items picker sheet / list-item-size picker sheet (shared shape)
Both sheets share one anatomy, only their copy/options differ — modeled as one generic
component, `FmSettingsOptionPickerSheet<T>` (see `settings_option_picker_sheet.dart`), matching
the prototype's own `deleteOptions`/`itemSizeOptions` builders (same `rowStyle`/`labelStyle`
shape, different value lists):
- Header row: title (`18px`/`w700`/`colors.textHi`, e.g. "Checked items"/"List item size") left,
  "Done" link (`15px`/`w700`/`colors.green`, closes the sheet) right. `padding: 4px 20px 6px`
  (T/X/B) — no `.prompt.md`/shell slot fits this (title text + Done together on one row), so,
  per the `FmJoinSharedListSheet`/`FmEditCategorySheet` precedent, `FmBottomSheet.onDone` is left
  `null` and this component draws its own header.
- Description line: `13px`/`w400`/`line-height:1.5`/`colors.textMuted`, `padding: 0 20px 8px`.
- Options card: `padding: 8px 20px 28px` outer, then a `colors.canvas`-filled,
  `1px colors.border`-bordered, `border-radius:10px` block (note: **not** `colors.surfaceCard`,
  and **not** unrounded like `FmSettingsGroup`'s card — the picker-sheet card is visually darker
  and rounded, a real difference from the Settings screen's own group cards, confirmed against
  `checkedSheetStyle`'s options container `background:#0b0e11` = `colors.canvas`).
- Each option row: `padding: 15px 16px` (not `FmSettingsRow`'s `16px 16px` — `SettingsScreen.md`
  §1 already flagged this exact discrepancy as "out of scope, belongs to this piece"), label
  left (`15px`, `w600`/`colors.textPrimary` when selected, `w500`/`colors.textSecondary`
  otherwise), green `20x20` checkmark (`M20 6L9 17l-5-5`, `stroke-width:2.6`, `colors.green`)
  right when selected, nothing when not. `1px colors.border` divider between rows (none before
  the first).
- Tapping any option both selects it *and* closes the sheet (`setDeleteTime`/`setItemSize` both
  set `..SheetOpen: false` in the same call) — not a separate explicit close step.

### 1b. Voice assistance sheet
Same header/description/card shape as 1a (title "Voice assistance", description "Available
voice assistants."), but its card holds a single **navigational** row, not a selectable option:
"Amazon Alexa" (`15px`/`w600`/`colors.textPrimary`) stacked above a status line
(`13px`/`colors.textMuted`, `margin-top:2px` — **always muted**, unlike the detail page's own
color-coded status, confirmed by the sheet's row only interpolating `{{ alexaStatusLabel }}`
with a fixed `#707a8a`, no `alexaStatusColor`), `18x18` chevron right, `padding:16px`. Tapping
it navigates to the voice-assistant detail page and does **not** itself close the sheet in the
prototype (`openVoiceDetail` sets `voiceSheetOpen:false` *and* `settingsSubView:'voiceDetail'`
together — functionally a navigation, not a toggle) — modeled here as: dismiss this sheet, then
push the detail page, since Flutter has no single-page state-swap equivalent.

### 1c. Voice-assistant detail page
Not a sheet — a full page (`showBack:true`, `navTitle:'Amazon Alexa'`), reached by tapping the
sheet's Alexa row. `padding:24px 16px 40px`:
- Status row: "Status" label (`15px`/`w600`/`colors.textPrimary`) left, status value
  (`13px`/`w700`/`0.4px` tracking/uppercase, `colors.green` if enabled else `colors.textMuted`)
  right, `space-between`, `margin-bottom:24px`.
- "How to use it" eyebrow (same `FmSettingsGroup`-style eyebrow token), then a
  `colors.surfaceCard`/`colors.border`-bordered, unrounded, `padding:4px 16px` card of 4
  numbered steps: mono/yellow index (`14px`/`w700`/`colors.yellow`, fixed `18px` width),
  instruction text (`14px`/`line-height:1.55`/`colors.textPrimary`... note the prototype's own
  `#c7ccd1` is closer to `textSecondary` than `textPrimary` — used `colors.textSecondary` here,
  flagged as an approximation since no exact token matches `#c7ccd1`), `1px colors.border`
  divider between steps (none after the last), `gap:14px` icon-to-text, `padding:16px 0` per
  step. `margin-bottom:28px` before the toggle button.
- Toggle button: full-width (`height:48px`, pill radius `9999`), label/style depends on state —
  see §2/§5.

## 2. Visual states

- **Picker option — selected**: `w600`/`colors.textPrimary` label + green checkmark (same
  precedent as `FmSettingsRow(selected:)` — the checkmark is a stroke on the row's own
  background, never a glyph on a green FILL, so `colors.green` is used directly, not
  `colors.textOnAccent`; explicitly re-checked for this piece per the brief's bug-class warning
  — no row here paints a green-filled background at all).
- **Picker option — unselected**: `w500`/`colors.textSecondary` label, no trailing content.
- **Voice-assistance sheet row**: single state, always shows the current Alexa status as muted
  trailing text under the "Amazon Alexa" label — no selected/unselected variant (it is a
  navigational row, not a picker option).
- **Detail page — status "Enabled"**: green, uppercase, e.g. from `alexaLinked == true`.
- **Detail page — status "Disabled"**: `colors.textMuted`, uppercase — `alexaLinked == false` or
  not signed in.
- **Detail page — toggle button, "enable" affordance**: filled `colors.yellow`, no outline, text
  `colors.checkGlyph` (same yellow-fill-button-text precedent already established by
  `FmJoinSharedListSheet._joinButton`, not `colors.textOnAccent` — that token is reserved for
  TEXT on a **green** fill per its own doc comment and the `FmChip` precedent that introduced it;
  this button's fill is yellow, a different established, already-vetted case). Label "Enable
  Amazon Alexa".
- **Detail page — toggle button, "disable" affordance**: `transparent` background,
  `1px colors.border` outline, text `colors.red`. Label "Disable Amazon Alexa".
- **Busy/loading** (real-app-only, no prototype equivalent — see §5): toggle button disabled
  (`onTap: null`) while a sign-in/disconnect network call is in flight, matching the pre-existing
  `_alexaBusy` no-op-tap convention `SettingsScreen.md` §2 already established for the Settings
  screen's own Alexa rows.

## 3. Gestures

- Tap only, everywhere: option rows, the voice-assistance sheet's Alexa row, the toggle button.
  Both picker sheets' Done link and their backdrop/handle-drag inherit `FmBottomSheet`'s existing
  drag-to-dismiss (no new gesture code needed — same shell as every other sheet in this library).

## 4. Drag & drop semantics

None — no reorderable content in any of the four sub-pieces.

## 5. Data behavior

- **Checked-items picker**: writes `SettingsService.setAutoDeleteMinutes(AutoDeleteMinutes)`.
  Options are the four fixed `AutoDeleteMinutes` values (`.label` already reads "N minutes",
  matching `DELETE_OPTS`' `"After N minutes".replace('After ', '')` reduction closely enough that
  no new label logic was added).
- **List-item-size picker**: writes `SettingsService.setListItemSize(ListItemSize)`, which in
  turn updates `SettingsService.itemSizeNotifier` (a `ValueNotifier<ListItemSize>`) — this is
  the app's existing, unchanged density-propagation mechanism: `shopping_list_page.dart` and
  `category_management_page.dart` both already listen to `itemSizeNotifier` (via
  `ValueListenableBuilder`, kept alive in the `IndexedStack` so tab switches don't require a
  re-read) and translate `ListItemSize` → `FmDensity` 1:1 by enum index
  (`FmDensity.values[itemSize.index]` / the `_ListItemSizeToFmDensity` extension in
  `category_management_page.dart`). This piece does not touch that mechanism at all — it only
  adds a new *trigger* (the picker sheet) that ends up calling the same
  `SettingsService.setListItemSize` the pre-existing inline rows already called.
- **Voice-assistance sheet → detail page**: no real "Alexa provider list" exists (the prototype's
  "Available voice assistants" copy is aspirational/singular in practice — only Amazon Alexa is
  ever shown) — kept as a single fixed row rather than inventing a multi-provider list model not
  evidenced anywhere (YAGNI).
- **Detail page status/toggle — reworked against the real backend, not the prototype's fake
  boolean**: `Food Manager.dc.html`'s `alexaEnabled`/`toggleAlexaEnabled` is a single local
  boolean with no real backend at all (`this.setState(s => ({ alexaEnabled: !s.alexaEnabled }))`
  — it does nothing observable outside the mock UI). The real app's Alexa integration
  (`SettingsScreen.md` §8) has no such single boolean — it has three real, independently-tracked
  facts: whether a Google account is signed in (`GoogleSignInService.currentAccount`), whether
  that account currently has an Alexa OAuth link (`VoiceLinkStatus.alexaLinked`, from
  `HouseholdRepository.fetchVoiceLinkStatus`), and which list (if any) is the designated voice
  list (`VoiceLinkStatus.designatedListName` — set/cleared per-list via
  `HouseholdRepository.designateVoiceList`/`unlinkVoiceList`, already exposed on the shopping-list
  page's own overflow menu, **unchanged, not touched by this piece**). Mapping used here:
  - `status` shown = "Enabled" (green) when `alexaLinked == true`, else "Disabled" (muted) —
    covers both "never signed in" and "signed in, not yet linked".
  - `toggle` button = "Disable Amazon Alexa" (red/outline) → calls the existing
    `HouseholdRepository.disconnectAlexa` when `alexaLinked == true`; otherwise "Enable Amazon
    Alexa" (yellow) → calls the existing `GoogleSignInService.signIn()` (idempotent if already
    signed in — it simply refreshes the account/re-confirms consent, matching
    `SettingsPage._signIn`'s existing behavior byte-for-byte) when `alexaLinked == false`.
  - **Flagged translation gap**: the real "enable" path cannot, from this page alone, actually
    reach `alexaLinked == true`, because linking additionally requires designating a specific
    list as the voice list — an action that only exists on a per-list menu (owner + signed-in
    gated), not here. Tapping "Enable Amazon Alexa" therefore only performs the sign-in half of
    what "enabling" means in the real app; the user still needs to visit a list's overflow menu
    afterward to finish linking. The prototype's single fake boolean has no equivalent gap
    (flipping it *is* the whole action), so this is a real, prototype-external limitation of the
    surface this page can drive — not a bug, but worth the owner's attention if a future story
    wants a single true one-tap "enable everything" action.
  - The 4 "How to use it" instruction strings are copied verbatim from the prototype (Alexa-skill
    setup steps) — real, provider-specific static copy, not per-provider data, so kept as a
    fixed default list on `FmVoiceAssistantDetail` rather than modeled as caller-supplied dynamic
    content (YAGNI; overridable via an optional constructor param if a future need arises).

## 6. Motion

Both picker sheets and the voice-assistance sheet reuse `FmBottomSheet`'s existing
drag-to-dismiss/backdrop-fade motion (see `bottom_sheet_shell.dart`'s own header for the full
trace) — nothing new. The detail page is a plain pushed `MaterialPageRoute`, using Flutter's
default push/pop transition (no prototype source for page-level transitions in this app — none
of this library's other pushed pages, e.g. `CategoryManagementPage`, add a custom one either).

## 7. Feedback loops

- Sign-in/disconnect failures on the detail page reuse `SettingsPage`'s existing
  `_friendlyAuthErrorMessage`/`SnackBar` pattern (unchanged, same as the Settings screen's own
  Alexa rows) — no new error-message logic invented for this piece.
- No toast/snackbar exists in the prototype for any of the four sub-pieces (checked-items/
  list-item-size selection is silent; the fake `toggleAlexaEnabled` shows nothing either) — none
  added beyond what the real sign-in/disconnect calls already trigger.

## 8. Composition — where each piece is wired in

- **Checked-items / list-item-size rows** (`lib/pages/settings_page.dart`): the previously-flagged
  `SettingsScreen.md` §5 "structural gap" (prototype shows one row + chevron opening a sheet; the
  pre-migration page showed the full option list inline) is now closed, since the destination
  sheet exists. `_settingsList()`'s "Checked items"/"List item size" groups are collapsed to a
  single `FmSettingsRow(trailingText: <current label>, chevron: true, onTap: <open sheet>)` each,
  matching the prototype's own `openCheckedSheet`/`openSizeSheet` trigger rows exactly. This is a
  real behavior change from the piece that came before (inline selection → sheet navigation) —
  flagged as the intended completion of that piece's documented gap, not a new one.
- **Voice-assistance sheet**: the prototype's own entry point (`openVoiceFromListActions`/
  `openVoiceFromContextMenu`, a per-list action / global hamburger menu — confirmed by
  `SettingsScreen.md` §8 and `ListActionsSheet.md` §8) is **not** rewired here. `ListActionsSheet.
  md` §8 already documents, as a deliberate, owner-flagged divergence, that
  `FmListActionsSheet`'s "Voice assistance" row and `shopping_list_page.dart`'s overflow-menu
  option are both wired to the existing real one-tap designate/unlink-voice-list toggle instead
  of opening a sheet — and explicitly notes that building this sheet "is not part of this task"
  (i.e., was deferred to this piece). Replacing that already-shipped, already-working real
  toggle with a detour through this sheet would be a functional regression (the real toggle does
  something the fake prototype flow never could — actually links/unlinks a specific list), so it
  stays untouched. Instead, this piece adds the voice-assistance sheet as a **new, additive**
  entry point from `SettingsPage`'s own Alexa section (`_alexaSection()`) — a
  "Voice assistance" chevron row, always visible, opening `FmVoiceAssistanceSheet` →
  `VoiceAssistantDetailPage`. This satisfies the piece's brief ("triggered from Settings' Alexa
  section") while leaving every existing designate/unlink call site exactly as it was (FR-010).
- **Voice-assistant detail page** (`lib/pages/voice_assistant_detail_page.dart`, new): composes
  `FmTopNavBar(title: 'Amazon Alexa', showBackButton: true)` + `FmVoiceAssistantDetail`, wiring
  `_googleAccount`/`_voiceLinkStatus`/`_signIn`/`_disconnectAlexa` from `SettingsPage` through via
  constructor callbacks/values (same "page owns service calls, design component takes plain
  params + callbacks" convention as every other page in this library).

## 9. Known bug-class checks (explicit, per this build-out's history)

- **(a) Row overflow at 360-412dp**: every text node in `FmSettingsOptionPickerSheet` (title,
  description, option labels) and `FmVoiceAssistanceSheet`/`FmVoiceAssistantDetail` (Alexa row
  label + status, status row label + value, each instruction step's text, the toggle button
  label) is wrapped `Expanded`/`Flexible` with `maxLines:1`/`TextOverflow.ellipsis` where a
  single-line truncation is appropriate (titles, option labels, status values), or left
  multi-line/wrapping where the prototype itself wraps (instruction body text, `line-height:1.55`
  — no `maxLines` cap, matching the prototype's unbounded `<div>`). Regression tests at
  360dp/412dp with deliberately long strings (long option labels, a long Alexa email-adjacent
  status string, a long instruction) are included for every row-shaped element — see
  `test/design/settings/settings_option_picker_sheet_test.dart` and
  `test/design/settings/voice_assistant_detail_test.dart`.
- **(b) Small text on a `colors.green` fill**: re-checked explicitly for this piece per the
  brief's warning. No row or button in any of the four sub-pieces paints text on a green-FILLED
  background — the picker sheets' checkmark is a stroke-only icon on the row's normal background
  (same as `FmSettingsRow`'s established precedent); the detail page's green usage is text-on-
  normal-background (`colors.green` as a `TextStyle.color`, not a fill) for the "Enabled" status
  label, and an icon-index color (`colors.yellow`, not green) for the instruction numbers. The
  only fill-plus-text combination anywhere in this piece is the toggle button's yellow fill,
  which uses `colors.checkGlyph` — the already-established, separately-vetted token for text on a
  **yellow** fill (see §2), not `colors.textOnAccent` (reserved for green fills specifically).

## Gaps / NEEDS CLARIFICATION

1. The detail page's "Enable Amazon Alexa" toggle only performs the sign-in half of the real
   linking flow (see §5) — full linking still requires a separate per-list action. Flagged for
   owner confirmation; not fixed here since it would mean inventing a list-picker UI with no
   prototype or existing-app source.
2. No screenshot available locally to confirm the picker sheets' exact card background
   (`colors.canvas` vs. some other dark value) pixel-for-pixel — read from `Food Manager.dc.html`'s
   literal `#0b0e11` (matches `colors.canvas`'s dark hex exactly), so treated as confirmed, not a
   gap, but noted per the "no screenshots" instruction.
