# Extraction Spec: Toast Notifications

**Source**: Claude Design project `766524e8-d2c7-4bfd-afa8-538a20382724`,
`components/feedback/Toast.{jsx,prompt.md}` (static anatomy reference) cross
-checked against `Food Manager.dc.html`'s live `<!-- TOAST -->` block (lines
314-328) and its state/handlers: `showToast` (line ~1022), `handleToast`
(line ~1029), and the toast-shape builder in the render method (lines
~1865-1901). Also `removeItem` (line ~1006, item-delete-undo trigger),
`confirmDeleteList`/`confirmLeaveList` (`ConfirmDialogs.md` §5/§7, list
-delete/leave-undo/info triggers), and the `add`/AI-categorization trigger
(line ~1055-1066). Read 2026-08-15.

## 0. Kind inventory — "error" is NOT real prototype behavior

The task inventory names three kinds ("undo, info, error"). Reading the
prototype's actual `showToast` call sites and the toast-shape builder found
**three real kinds, but they are `undo`, `info`, and a third, unnamed-in
-the-render-switch kind triggered by `kind: 'added'`** (used for the
AI-categorization toast, e.g. `add()` line 1066: `this.showToast({ kind:
'added', label })`). Grepped the entire file for `'error'`/`"error"` and any
`kind === 'error'`-shaped branch: **zero matches**. There is no error/failure
toast anywhere in the prototype — every `showToast` call site is a success
-path notification (item/list deleted-with-undo, list left, list duplicated,
list/code joined/shared, AI-sort result, duplicate-item rejection is handled
by the *page's* pre-existing ad hoc toast, not a prototype-sourced "error"
concept — see §9).

Per spec.md FR-005 ("a component with no traceable source in the prototype
MUST NOT be implemented") and this project's established convention for a
prior similarly-gapped inventory item (cross-category drag was confirmed
absent and not built), **no `error` kind is implemented**. `FmToastKind` has
exactly three values: `undo`, `info`, `added` — the three the render
`if/else if/else` in `Food Manager.dc.html` (lines 1868/1883/1891) actually
produces. Flagged for owner confirmation that "error" was inventory wording,
not a missed prototype state. If a genuine error/failure toast is needed
later (e.g. a network failure once server sync ships), it should be added
against a real call site then, not speculatively here.

## 1. Anatomy & layout

Shared shape across all three kinds (`Food Manager.dc.html` lines 316-326,
identical structure per kind, only the style/content values inside differ):

- **Outer slot**: `padding:0 12px 8px;flex-shrink:0` — sits between the item
  list and the add bar in the shopping-list screen's column (and the
  equivalent spot above Lists Home's add bar). This 12px/8px inset is the
  *toast slot's* padding, not the toast card's own — ported as the toast
  host's margin (`EdgeInsets.fromLTRB(12, 0, 12, 8)`), matching what
  `shopping_list_page.dart`'s pre-existing ad hoc `_toastOrUndoBar()` already
  used for its own container margin.
- **Card**: `overflow:hidden`, no border-radius anywhere in `wrapStyle` for
  any kind (square corners — `FmRadius.none`, consistent with the token
  guide's "0px for rows/blocks").
  - `undo`: `background:#1FD07A` (`colors.green`), `cursor:pointer`.
  - `info`/`added`: `background:#1e2329` (`colors.surfaceCard`),
    `border:1px solid #2b3139` (`colors.border`), `cursor:default`.
- **Content row**: `display:flex;align-items:center;justify-content:
  space-between;padding:13px 16px`.
  - **Icon + text group**: `display:flex;align-items:center;gap:10px`.
    - Icon: inline SVG, `stroke`/`fill` per kind (see §2).
      - `undo`: 18×18 checkmark-in-circle (`M3 7v6h6 / M3.5 13a9 9 0
        1 0 2.6-6.4L3 9`), stroke `#181a20`, `strokeWidth:2`.
      - `info`: 16×16 plain checkmark (`M20 6L9 17l-5-5`), stroke
        `#1FD07A` (`colors.green`), `strokeWidth:2`.
      - `added`: 16×16 filled 4-point sparkle/star (`M12 2l1.6 6.4L20
        10l-6.4 1.6L12 18l-1.6-6.4L4 10l6.4-1.6z`), fill `#1FD07A`
        (`colors.green`).
    - Text: `font-size:14px`.
      - `undo`: `font-weight:600`, color `#181a20`.
      - `info`/`added`: `font-weight:500`, color `#eaecef`
        (`colors.textPrimary`).
  - **Action** (right-aligned, `justify-content:space-between` against the
    icon+text group): only rendered when non-empty.
    - `undo`: text `"Undo"` (`handleToast`'s call sites always pass a fixed
      literal `'Undo'` copy — the render's own text is the *toast* rendering
      `'Undo'` in the builder, uppercased visually via `text-transform:
      uppercase` on `actionStyle`, `font-size:13px;font-weight:700;
      letter-spacing:0.6px;color:#181a20`).
    - `added`: text `"AI"`, `font-family:'JetBrains Mono',monospace;
      font-size:12px;font-weight:600;color:#1FD07A;text-transform:uppercase;
      letter-spacing:0.4px`.
    - `info`: `display:none` — no action.
- **Countdown bar** (only `undo`; `info`/`added` render `barTrack:{height:
  '0px'}`, i.e. nothing):
  - Track: `height:3px;background:rgba(24,26,32,0.18)`.
  - Fill: `height:100%;background:#181a20;transform-origin:left;animation:
    mbShrink 4s linear forwards` — scales from `scaleX(1)` to `scaleX(0)`
    over exactly the toast's own 4000ms auto-dismiss window (§5), i.e. the
    bar visually drains in lockstep with the dismiss timer, not a separately
    -tuned duration.

**Text content per trigger** (not per-kind — varies by call site, §5):
`${name} deleted` (list undo) / `${name} removed` (item undo) / arbitrary
`t.text` (info: `'Left "<name>"'`, `'List duplicated'`, `'Joined "<name>"'`,
`'Code shared via <label>'`) / `Sorted into ${label}` (added).

## 2. Visual states

- **Default** — the only state per kind; no loading/empty/disabled variant
  exists for a toast (it's a fire-and-forget notification, not an
  interactive form control).
- **Per-kind styling** — the three-way split in §1 is itself the state
  space: `undo` (solid green, checkmark, "Undo" action, draining bar),
  `info` (dark card, plain checkmark, no action, no bar), `added` (dark
  card, sparkle, "AI" action, no bar).
- **No disabled/locked treatment observed** — `error` kind not real, see §0.

## 3. Gestures

- **Tap anywhere on the toast body**: `onClick="{{ onToastClick }}"` wires
  the *entire* wrapper `<div>` to `handleToast` for every kind (line 317)
  — but `wrapStyle.cursor` is `'pointer'` only for `undo` and `'default'`
  for `info`/`added` (§1). Reading `handleToast` (lines 1029-1053): for
  `kind==='undo'` it performs the undo mutation (§5) and clears the toast;
  for any other kind it just clears the toast (early-dismiss) — so an
  `info`/`added` toast IS technically clickable-to-dismiss via the shared
  handler, but the `cursor:default` styling signals no such affordance was
  intended for the user to discover. **Translation decision**: `FmToast`
  wires `onTap` only for `kind: undo` (matching the visible `cursor:
  pointer` affordance and the only kind with a real action); `info`/`added`
  toasts are non-interactive and simply auto-dismiss on their own timer,
  rather than porting the incidental-looking early-dismiss-on-tap side
  effect for kinds the prototype visually marks as non-clickable. Flagged
  for owner confirmation.
- No swipe/long-press/drag affordance on any kind.
- Only one toast exists at a time: `showToast` unconditionally replaces
  `state.toast` and resets the dismiss timer (`clearTimeout(this.
  _toastTimer)` then a fresh `setTimeout`) — a second toast firing while one
  is showing does not queue, it immediately replaces the first.

## 4. Drag & drop semantics

None observed — toasts are not draggable/reorderable/droppable.

## 5. Data behavior

- **Auto-dismiss timing** (`showToast`, line 1026):
  `t.kind === 'undo' ? 4000 : 2600` — i.e. **undo = 4000ms**, **every other
  kind (`info`, `added`) = 2600ms**. Confirmed by the also-explicit
  `ConfirmDialogs.md` extraction (§5/§7: delete-list-undo toast 4s, leave
  -list-info-toast 2.6s) and the countdown-bar's own `mbShrink 4s` animation
  matching the undo branch's 4000ms exactly.
- **Undo restoration** (`handleToast`, lines 1033-1049): two undo scopes —
  - `scope: 'list'` (`confirmDeleteList`): re-inserts the deleted `ShoppingList`
    into `state.lists` at `Math.min(t.index, lists.length)` — the exact
    original index it was removed from, not just appended.
  - scope-less (`removeItem`, item delete): re-inserts the deleted item into
    the *matching list's* `items` array at `Math.min(t.index, items.length)`.
  Both are full restores (position-preserving), not just "re-open the item".
- **Trigger inventory** (every `showToast` call site in
  `Food Manager.dc.html`):
  | Call site | kind | text | action | duration |
  |---|---|---|---|---|
  | `removeItem` (item delete) | `undo` | `"<item> removed"` | Undo | 4000ms |
  | `confirmDeleteList` | `undo` | `"<list> deleted"` | Undo | 4000ms |
  | `confirmLeaveList` | `info` | `'Left "<list>"'` | — | 2600ms |
  | `add()` (AI categorization) | `added` | `"Sorted into <category>"` | AI | 2600ms |
  | cross-category drop (line 1159) | `info` | `"<item> moved to <category>"` | — | 2600ms |
  | uncategorise-category (line 1290) | `info` | `"<category> moved to Uncategorised"` | — | 2600ms |
  | add-category (line 1315) | `info` | `"<category> added"` | — | 2600ms |
  | duplicate list (line 1606) | `info` | `"List duplicated"` | — | 2600ms |
  | join shared list (line 1685) | `info` | `'Joined "<list>"'` | — | 2600ms |
  | share code (line 1689) | `info` | `"Code shared via <label>"` | — | 2600ms |
  | `confirmRemovePerson` | — (no toast at all, `ConfirmDialogs.md` §5) | | | |
  Only `removeItem`/`confirmDeleteList` are `undo`; only `add()` is `added`;
  everything else that fires is `info`.

## 6. Motion

- **Entrance**: `animation: mbToastIn .18s ease` on every kind's `wrapStyle`
  — `@keyframes mbToastIn { from { transform: translateY(120%); } to {
  transform: translateY(0); } }` (lines 16-17). Slides up from fully off
  -screen-below to rest, 180ms, `ease`.
- **Countdown bar drain** (`undo` only): `mbShrink 4s linear forwards`,
  `@keyframes mbShrink { from { transform: scaleX(1); } to { transform:
  scaleX(0); } }` (line 16) — linear, exactly matching the 4000ms dismiss
  window (§5).
- **Exit**: no matching `@keyframes`/transition for removal — the prototype
  just unmounts the toast (`toast: null`) the instant its timer fires or it's
  tapped; there is no fade/slide-out. Ported as-is (no exit animation) —
  flagged as an intentional gap-fill precedent already established for
  `ConfirmDialogs.md`'s "no exit transition, no CSS defines one" case, not a
  literal omission here.

## 7. Feedback loops

- The toast system *is itself* the feedback-loop primitive other components
  compose (`FmConfirmDialog`'s delete/leave flows, `FmAddItemBar`'s
  AI-categorization result, `FmListRow`'s delete-undo) — see §8.
- No haptics-equivalent cue accompanies a toast anywhere in the prototype
  (haptic feedback in this app is reserved for drag-start, per
  `ItemRow.md`/`ListsHome.md`) — not added here either.

## 8. Composition

- `FmToast` is a leaf presentational widget (kind/text/action/progress/
  onTap) — it does not compose any other library component.
- It is **triggered by** other components/pages, never the reverse:
  `FmConfirmDialog`'s delete-list confirm (`ConfirmDialogs.md` §7),
  `ShoppingListPage`'s item swipe-delete and AI-categorization-on-add,
  `ListsHomePage`'s list delete. The composition boundary matches
  `ConfirmDialogs.md` §7/§8 exactly: the triggering page/component owns the
  toast call, `FmToast`/its host knows nothing about what triggered it.
- **Presentation pattern**: unlike `FmConfirmDialog`/`FmBottomSheet` (which
  use `showDialog`/`showModalBottomSheet` overlays), the prototype's toast
  is an **inline slot within the page's own layout column** (`<!-- TOAST
  -->`, between the item list and the add bar — §1), not a floating overlay.
  Both pre-existing ad hoc implementations in `lib/pages/
  shopping_list_page.dart` (`_toastOrUndoBar()`) and `lib/pages/
  lists_home_page.dart` (`_undoBar()`) already follow this inline-in-Column
  pattern rather than a `SnackBar`/`OverlayEntry`. `FmToastHost` (this
  component's presenter) is built to match: a stateful widget dropped
  directly into a page's `Column`, not an overlay — see `toast.dart`'s
  header for the full rationale.

## 9. Translation decisions summary

1. `FmToastKind` = `{undo, info, added}` — no `error` kind; see §0.
2. `onTap` wired only for `kind: undo`; `info`/`added` are presented as
   non-interactive (matching `cursor:default`) rather than porting the
   shared-handler's incidental early-dismiss-on-tap for those kinds — §3.
3. `FmToastHost`, an inline (non-overlay) presenter matching the
   prototype's own inline toast slot and this project's two pre-existing ad
   hoc implementations — §8. `showFmToast`-style helpers are provided as
   convenience methods on the host's state, not a global `OverlayEntry`
   -based API, since neither the prototype nor the existing app ever floats
   a toast above other content.
4. Countdown-bar duration is derived from the same 4000ms timer driving
   dismiss (`AnimationController(duration: 4000ms)`), not a separately
   -tracked value — guarantees they can't drift apart, matching the
   prototype's `mbShrink 4s` being hard-coded to the same 4000ms as its
   dismiss `setTimeout`.
5. Icon/text colors on the solid-green `undo` background use
   `colors.textOnAccent` (2026-08-15 correction — this point originally
   said `colors.checkGlyph`, matching an early draft of this component;
   that token turned out to be tuned for icon-scale content (3:1) and
   measured only ~3.97:1 as small TEXT against light-theme `colors.green`,
   under WCAG's 4.5:1 small-text bar — the same bug class flagged in prior
   pieces' reviews for fixed icon colors going low-contrast in light
   theme, this time not avoided by construction but caught by critic
   review and fixed by adding `textOnAccent`, a token specifically for
   this "small text directly on `colors.green`" case; see
   `FmColorScheme.textOnAccent`'s doc comment and the matching `FmChip`
   fix). `colors.green` itself is `#12925A` in light vs `#1FD07A` in dark.
6. `lib/pages/shopping_list_page.dart`'s pre-existing `_showToast()` already
   renders every one of its calls (`"Sorted into <category>"` AND the
   duplicate-item rejection `'"<name>" is already on your list'`) with the
   same sparkle/"AI" visual — i.e. it never distinguished a genuine `added`
   -kind toast from an ad hoc duplicate-item notice. This migration
   preserves that exact existing behavior (both still render as `FmToastKind
   .added`) rather than inventing a new `info`-kind duplicate-item toast
   the prototype/pre-migration app never had — flagged for owner
   confirmation that the duplicate-item case ought to be its own thing
   (arguably `info`, since it's not an AI-sort result) in a future pass.
7. `lib/pages/lists_home_page.dart`'s pre-existing `_undoBar()` renders a
   flat green bar with **no** countdown-bar animation at all (unlike
   `shopping_list_page.dart`'s equivalent, which already had an
   `AnimationController`-driven fill). Migrating both pages onto the same
   `FmToastHost` fixes this inconsistency for free — Lists Home's undo
   toast now gets the same draining bar the prototype specifies, closing a
   pre-existing fidelity gap rather than introducing a new deviation.
