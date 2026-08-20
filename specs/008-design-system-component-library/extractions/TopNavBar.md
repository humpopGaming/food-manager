# Extraction Spec: TopNavBar

**Status**: Draft — no `components/nav/TopNavBar.*` exists in the design project's
inventory (`core/PillButton`, `core/Chip`, `lists/ItemRow`, `lists/CategoryRow`,
`settings/SettingsRow`, `feedback/Toast`, `overlays/BottomSheet` only). Derived directly
from `Food Manager.dc.html`'s `<!-- TOP NAV -->` block (lines 31–64 of the mirrored copy)
and its backing `render()`/event-handler logic, per spec.md's rule for elements with no
`.prompt.md` entry: "derive its spec from the prototype + screenshots, record it as a
translation decision, and flag it for the owner to confirm — do not silently invent it."
**Please confirm this matches intent before treating it as settled**, same convention as
`category_header.dart`.

Source read: Claude Design project `766524e8-d2c7-4bfd-afa8-538a20382724`,
`Food Manager.dc.html`, mirrored copy read 2026-08-15. No screenshots of the nav bar are
available in the local mirror (`screenshots/*.png` intentionally not mirrored) — flagged
per the task instructions rather than guessed; nothing below depended on one, the HTML/JS
fully resolves anatomy and behavior.

## 1. Anatomy & layout

Single flex row, one per screen, rendered at the top of the `AndroidDevice` shell
(shared across every screen — Lists Home, a single list's items, Reorder categories,
Settings), *not* a native platform app bar in the prototype (it's an ordinary `<div>` in
the same document flow as the rest of the screen).

- Outer row: `display:flex; align-items:center; gap:6px; padding:10px 10px 10px 6px;
  flex-shrink:0`. Background is the screen canvas color (no distinct nav background —
  it's transparent over the canvas in the source, i.e. `colors.canvas`). Total height ≈
  60px (40px tallest child + 10+10 vertical padding).
- **Back button** (conditional on `showBack`): 40×40px tap target, transparent
  background, no border, `color:#eaecef` (→ `textPrimary`). Icon: 24×24 arrow-left,
  `stroke-width:1.8`, paths `M19 12H5` and `M12 19l-7-7 7-7`.
- **Title**: `flex:1; min-width:0; padding-left: {{ navTitlePad }}`. Text:
  `font-size:20px; font-weight:700; letter-spacing:-0.4px; line-height:1.1; color:#fff`
  (→ `textHi`), single line, `white-space:nowrap; overflow:hidden; text-overflow:ellipsis`.
  `navTitlePad` is `'0px'` when the back button is showing, `'10px'` when it isn't (so the
  title still gets breathing room from the row's own 6px left padding when there's no
  back button eating into it).
- **Collaborators icon** (conditional on `showCollabIcon`): 38×40px tap target,
  transparent, `color:#9aa3af` (→ `textSecondary`). Icon: 20×20 two-person/"users" glyph,
  `stroke-width:1.8`, paths `M17 21v-2a4 4 0 0 0-4-4H7a4 4 0 0 0-4 4v2`,
  circle `cx=9 cy=7 r=4`, `M23 21v-2a4 4 0 0 0-3-3.87`, `M16 3.13a4 4 0 0 1 0 7.75`.
- **Share icon** (conditional on `showListNavActions`): 38×40px tap target, transparent,
  `color:#9aa3af` (→ `textSecondary`). Icon: 21×21 "share nodes" glyph,
  `stroke-width:1.8`, three circles (`18,5,r3` / `6,12,r3` / `18,19,r3`) joined by lines
  `M8.6 10.6l6.8-3.8` and `M8.6 13.4l6.8 3.8`.
- **Overflow ("kebab") button** (conditional on `showContextMenu`): 36×40px tap target,
  transparent, `color:#707a8a` (→ `textMuted`). Icon: 20×20, three filled (not stroked)
  dots, `fill:currentColor`, circles at `cx=12, cy∈{5,12,19}, r=1.7`.
- **Overflow menu popover** (conditional on `contextMenuOpen`): full-screen invisible
  backdrop (`position:fixed;inset:0`) that closes the menu on tap; the menu itself is
  `position:absolute; top:52px; right:10px; background:#1e2329` (→ `surfaceCard`);
  `border:1px solid #2b3139` (→ `border`); `border-radius:10px`; `min-width:200px`;
  `box-shadow:0 14px 34px rgba(0,0,0,.55)`. Each option row: `padding:14px 16px;
  font-size:14px; font-weight:600; color:#eaecef` (→ `textPrimary`), or `#f6465d`
  (→ `red`) for a "danger" row (e.g. "Delete list", "Leave list").

No component in this project uses tokens named specifically for the nav bar — all
colors/sizes above map onto the *existing* `FmColorScheme`/typography ramp; no new color
tokens are needed. Two new spacing/size constants are needed that have no existing
`FmSpacing` equivalent (icon-button footprints) — added to `FmSpacing` with a sourced
comment (see component file).

## 2. Visual states

- **Default** — title only, no back/collab/share/overflow (e.g. would occur if a screen
  wired nothing; doesn't actually occur in the live app since every real screen shows at
  least the overflow button or the back button, but the component must support it: an
  entirely bare bar with just a left-padded title).
- **Back button shown/hidden** — see gating logic in §5.
- **Collaborators icon shown/hidden** — independent of share icon; both can show
  together (e.g. an owned, shared list) or neither (an unshared owned list, or a list
  shared *to* this device).
- **Share icon shown/hidden** — see §5.
- **Overflow button shown/hidden** — hidden whenever the resolved option list for the
  current screen is empty (`showContextMenu = contextMenuOptions.length > 0 &&
  !settingsSubView`).
- **Overflow menu open/closed** — closed by default; opens on tapping the kebab, closes
  on: tapping the kebab again, tapping any option (which also runs that option's
  action), or tapping anywhere outside the menu.
- **Long title** — title is single-line and ellipsis-truncates rather than wrapping;
  the prototype pre-truncates *list* names to 20 chars + "…" before they ever reach the
  nav title (`listNavName`), but the nav bar's own CSS additionally ellipsis-truncates
  regardless (belt-and-braces — screen titles like "Reorder categories" or "Amazon
  Alexa" are never pre-truncated, so the CSS truncation is the only guard for those).
  No disabled/locked/error/empty states apply to this component — it has no data-driven
  content besides the title string and the option list.

## 3. Gestures

- **Tap back button** → `goBack()`. No long-press/swipe variant.
- **Tap collaborators icon** → `openCollabFromNav()` (opens the Collaborators bottom
  sheet — a different component, out of scope here; this bar only exposes the callback).
- **Tap share icon** → `shareFromTopNav()` (opens the Share List bottom sheet, likewise
  out of scope here).
- **Tap overflow button** → `toggleContextMenu()` (flips `contextMenuOpen`).
- **Tap an overflow option** → runs `opt.onSelect`, which in every observed handler
  (`openReorderCategories`, `goToSettings`, `deleteActiveListFromMenu`,
  `askLeaveListFromMenu`, `openVoiceFromContextMenu`) also sets `contextMenuOpen: false`
  as part of the same state update — i.e. **every** option closes the menu as a side
  effect of firing, there is no option that leaves the menu open.
- **Tap outside the menu (the backdrop)** → `closeContextMenu()` (closes without running
  any option).
- No drag, no long-press, no swipe anywhere in this component.

## 4. Drag & drop semantics

None observed in prototype.

## 5. Data behavior

The nav bar's own props are entirely *derived* by the screen/view-model, not owned by
the bar itself — this extraction records what drives each derived prop so the Flutter
version's callers can reproduce the same gating, but the `FmTopNavBar` widget itself
takes the already-resolved booleans/strings as plain parameters (matching the
`ItemRow`/`CategoryHeader` precedent of being presentation-only).

- `showBack = !!settingsSubView || inList || (!inList && activeTab === 'settings')` —
  i.e. shown on every screen except the two "home" screens (Lists Home, and — although
  unreachable in isolation since Settings always sets showBack — nothing is ever shown
  with `showBack:false` except Lists Home itself).
- `navTitle`:
  - `settingsSubView === 'voiceDetail'` → `'Amazon Alexa'`
  - else if `inList`: `listSubView === 'cats'` → `'Reorder categories'`, else the
    active list's name (pre-truncated to 20 chars + "…" if longer)
  - else: `activeTab === 'settings'` → `'Settings'`, else `'Shopping lists'`
- `showCollabIcon = inList && listSubView === 'items' && !!activeList &&
  (activeList.sharedWith || []).length > 0` — only on a list's item view, and only when
  that list actually has collaborators (regardless of ownership).
- `showListNavActions` (share icon) `= inList && listSubView === 'items' &&
  !(activeList && activeList.owner)` — only on a list's item view, and only when this
  device is the **owner** (a list with an `owner` field is one shared *to* this device
  by someone else — those can't be (re)shared from here).
- `contextMenuOptions` (and therefore `showContextMenu`) is resolved per screen:
  - list items view, **owned** list: `Manage categories`, `Voice assistance`,
    `Delete list` (danger), `Settings`
  - list items view, list **shared to this device** (has `owner`): `Leave list`
    (danger), `Settings`
  - "Reorder categories" view (`listSubView === 'cats'`): `Settings` only
  - Lists Home (`!inList && activeTab === 'lists'`): `Settings` only
  - everything else (Settings tab itself, its Alexa detail subview): no options, bar
    hides the overflow button entirely.

Since Flutter's `Navigator` push/pop model (per CLAUDE.md — a single stack, no named
routes) already gives each of these "screens" its own page/route rather than the
prototype's single-page state machine, the equivalent Flutter gating is: each *page*
decides its own `title`/`showBackButton`/icon-visibility/`menuOptions` when it builds
`FmTopNavBar`, mirroring the table above rather than the bar re-deriving it from global
app state. `onBack` is whatever that page's existing back action is (typically
`Navigator.of(context).pop()`, but see the "Reorder categories" note in the component
file for a nuance).

## 6. Motion

No CSS `transition` is applied anywhere in the `<!-- TOP NAV -->` block, nor in the
`contextMenuOpen` conditional render (it's a plain `sc-if` mount/unmount, not an
animated open/close). **None observed in prototype** for this component. Flutter's
`PopupMenuButton` default open/close (a brief fade+scale) is therefore a translation
*addition*, not a ported value — flagged as a deviation in the component file, not
something to suppress, since a menu that pops with literally zero animation would read
as janky on Android and Material's own default is the idiomatic replacement.

## 7. Feedback loops

None observed in prototype — the nav bar itself fires no toast and offers no undo; it
only opens sheets/menus/navigates. (Compare `Toast`, which is a separate component.)

## 8. Composition

- Triggers the **Collaborators bottom sheet** (via the collaborators icon) and the
  **Share List bottom sheet** (via the share icon) — both out of scope for this
  component; `FmTopNavBar` only exposes `onCollaboratorsTap`/`onShareTap` callbacks for
  the caller to wire to those sheets.
- The overflow menu is NOT a separate design-system component in the inventory (no
  `overlays/Menu` or similar) — it's built directly into this bar using Flutter's
  `PopupMenuButton`, per FR's guidance to prefer it since it already dismisses on
  outside tap and this bar's menu has no bespoke positioning/animation that
  `PopupMenuButton` can't approximate (see §6).
