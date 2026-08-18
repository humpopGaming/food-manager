# Extraction spec: Lists Home

Source: Claude Design project `766524e8-d2c7-4bfd-afa8-538a20382724`,
`Food Manager.dc.html`, read 2026-08-15 (local mirror at
`specs/008-design-system-component-library/design-source/Food Manager.dc.html`).
No `components/` entry exists for any of the three pieces below (list row,
empty state, add-list bar) — same situation as `TopNavBar`/`CategoryHeader`:
derived directly from the prototype markup (lines ~150-187, ~367-380) and
its `render()`/event-handler logic (`listRowDown`/`listRowMove`/`listRowUp`/
`listRowTap`/`listRowCancel` around line 1451-1543, the `listsView` builder
around line 1978-2013, `addList`/`onNewListKey`/`titleCase` around line
763-765 and 1522-1529). **Please confirm this matches intent before treating
it as settled**, per the spec's Design Source of Truth section.

Existing counterpart read for context: `lib/pages/lists_home_page.dart`
(pre-this-feature) already implements a working version of this screen with
real service wiring — its drag-reorder mechanism (`ReorderableListView` +
`ReorderableDelayedDragStartListener`, `buildDefaultDragHandles: false`) is
the one being preserved per the owner's explicit instruction (see FR-005b
Gestures/Drag & drop sections below) rather than the prototype's manual
pointer-event drag engine (`listRowDown`/`listRowMove`/`listRowUp`).

## 1. Anatomy & layout

### `FmListRow` (one row of the list-of-lists)

- Container, full width, padding `16px` all sides (`fgStyle.padding`),
  background `surfaceCard` (`#1e2329`), `1px solid border` (`#2b3139`)
  border all sides (`fgStyle.border`) — no left-accent border (unlike
  `ItemRow`), no radius (`FmRadius.none`, rows are always square-cornered
  per spec.md's token table).
- A `Row` with `12px` gap (`fgStyle.gap`) between: (1) an `Expanded` name
  column, (2) an optional badge (owner-received XOR shared-by-me — see
  Visual States), (3) a drag grip — **always present**, unlike `ItemRow`'s
  grip which hides when `checked` (list rows have no analogous "done"
  state, so the grip is unconditional; confirmed by the prototype: the
  `row.gripStyle` div is not wrapped in any `sc-if`, unlike `item.showGrip`).
- Name column: list name, `16px`/`w600`/`-0.1px` tracking, white/`textHi`,
  single line + ellipsis (`white-space:nowrap;overflow:hidden;text-overflow:
  ellipsis`) — identical numbers to `FmItemRow`'s large-density name style,
  so `FmListRow` reuses `FmTypography.itemName(FmDensity.large)` rather than
  defining a new style (list rows are not density-scaled at all — no
  density variable is read anywhere in the `listsView` builder, confirmed
  by grep; `FmListRow` takes no `density` parameter).
- Progress line below the name, `3px` top margin: mono, `12px`/`w500`,
  tabular figures, `textMuted` (`#707a8a`) — identical numbers to
  `FmItemRow`'s large-density qty style (which has no hardcoded color),
  so `FmListRow` reuses `FmTypography.qty(FmDensity.large)` + an explicit
  `textMuted` color override.
- Owner/shared badge: `30×30` circle, `canvas` background, `1px border`,
  centered `16×16` icon — same badge shell as `TopNavBar`'s icon buttons,
  no existing token for the diameter (`ItemRow`/`TopNavBar` don't have a
  circular badge), added as new `FmSpacing.listRowBadgeSize`/
  `listRowBadgeIconSize` tokens.
- Drag grip: the same six-dot glyph as `ItemRow`'s grip
  (`ItemRowDragGrip`, `18×18` — matches `FmSpacing.itemRow[FmDensity.large]!
  .gripSize` exactly), reused directly rather than re-implemented, per the
  file's own "not an independent component, just named for tests" note —
  it turns out to be reusable across two rows, not private to `ItemRow`
  after all.

### `FmListsHomeEmptyState`

- Centered block, `60px` top / `32px` sides / `40px` bottom padding.
- Title "No lists yet" — `26px`/`w700`/`-0.6px` tracking, white/`textHi`,
  `8px` bottom margin.
- Subtitle "Add your first shopping list below." — `14px`/`w400`,
  `textMuted`.
- **No** green-underlined trailing period — that decoration belongs to the
  *shopping-list* screen's empty state ("Nothing to grab.", a different
  `sc-if` block entirely, `showShopping > isEmpty`, line ~220-223 of the
  prototype), not this one. See "Gap fixed" note below.

### `FmAddListBar`

- Outer bar: `10px 12px 12px` padding (T/R+L/B), `1px solid border` top
  rule, `canvas` background.
- `Row`, `10px` gap: an `Expanded` floating-label field, then a `52×52`
  submit button.
- Field: `52px` tall, `10px` radius (new token, see below), background
  `border` color (`#2B3139` — yes, the *border* token reused as a fill
  here; that's the prototype's own literal, not a mistake ported forward).
  A static label "Name" pinned top-left (`11px`, `textMuted`,
  non-interactive) sits above the input's own text, which is inset with
  `26px` top padding to clear the label. Input text `16px`/`w600`,
  `textPrimary`; placeholder "Add a list", `textFaint`.
- Submit button: `52×52`, `10px` radius, plus-glyph icon (`M12 5v14 M5
  12h14`, stroke `2.6`). Background `green` + icon `canvas`-colored when
  the trimmed field is non-empty; background `border` + icon `textMuted`
  when empty (`addListBtnStyle`/`addListBtnIconColor`). Background
  transition: the prototype's `addListBtnStyle` object literal sets
  `transition` **twice** (`'background 150ms ease'` then, further down the
  same object, `'background .12s ease'`) — in JS object literals the later
  key wins, so the *effective* value is `120ms ease`, not `150ms`. This
  also happens to match what `lists_home_page.dart`'s pre-existing add bar
  already used (`AnimatedContainer(duration: 120ms, curve: easeInOut)`), so
  it's ported as `FmMotion.addButtonBg` (120ms) + `FmMotion.addButtonBgCurve`
  (`Curves.easeInOut`) rather than the naive 150ms a shallower read would
  produce.

## 2. Visual states

- `FmListRow`: no owner/shared badge (private, unshared list); owner badge
  (received from someone else, `list.owner` truthy in the prototype — the
  Flutter port's equivalent is "shared but not owned by this device");
  shared badge (owned by this device and shared with others, `list.
  sharedWith.length > 0` — Flutter port: "shared and owned by this
  device"). These two are mutually exclusive in the prototype's own data
  model (a list is either received-from-someone XOR shared-by-me, never
  both), matched here as a single `FmListRowBadge` enum
  (`none`/`ownedByOther`/`shared`) rather than two independent booleans.
- Dragging (`lifted` in the prototype, `dragging` param here): background
  swaps from `surfaceCard` to `border` color (`fgStyle` lines 1989-1990 vs.
  1997-1998), and the grip tints `green` instead of `textDisabled`
  (`gripStyle.color`). The prototype additionally applies `scale(1.03)`
  and a `0 22px 46px rgba(0,0,0,.72)` box-shadow while lifted — **not**
  ported onto `FmListRow` itself: `ReorderableListView`'s own default
  `proxyDecorator` already elevates/shadows the dragged item during a
  native Flutter reorder drag (this is the "existing drag-reorder
  mechanics, preserved unchanged" constraint from the task — adding a
  second, independent shadow/scale on top of Flutter's own drag proxy
  risks a visibly doubled shadow that has no prototype screenshot to
  verify against). Flagged as a deliberate, documented deviation, not an
  oversight — happy to add it if the owner confirms after seeing it live
  in the Widgetbook viewer / on device.
- Empty state: shown when the list-of-lists is empty (`noLists`); the
  add-list bar itself is unconditional (`showListsHome`, not gated on
  `hasLists`) — it stays visible even with zero lists, so a first list can
  always be added.

## 3. Gestures

- **Tap** (single): opens the list. Debounced against double-tap via a
  timer, not fired immediately — `listRowTap` sets `_lastListTap` and
  schedules `openList` after `300ms` if no second tap on the same row ID
  arrives first (line 1540-1542).
- **Double-tap**: opens the list-actions sheet (rename/duplicate/delete/
  share/etc.) instead of the list, if a second tap on the *same* row
  lands within `300ms` of the first (`(now - last.time) < 300`, line
  1534) — the pending single-tap's `openList` timer is cancelled
  (`clearTimeout(this._listTapTimer)`).
  - Flutter port: `lib/pages/lists_home_page.dart`'s pre-existing
    `InkWell(onTap: ..., onDoubleTap: ...)` already implements this exact
    disambiguation using Flutter's own gesture-arena double-tap detector,
    whose default timeout (`kDoubleTapTimeout`) is also `300ms` — no
    custom timer needed, ported as-is into `FmListRow`'s `onTap`/
    `onDoubleTap` callback parameters (already-resolved callbacks, same
    pattern as `FmTopNavBar`'s `onBack`/`onCollaboratorsTap`/etc.).
- **Long-press-and-hold-then-drag** (reorder): after a `300ms` hold with
  <8px of movement, the prototype enters `reorder` mode (`listRowDown`'s
  `setTimeout(..., 300)`, line 1459-1465) and every subsequent
  pointer-move updates `targetIndex` from vertical delta / row height
  (line 1467-1476); release commits the reorder if `targetIndex !==
  startIndex` (line 1493-1504).
  - Flutter port: **preserved unchanged**, per explicit owner instruction
    — `lib/pages/lists_home_page.dart` already implements this via
    `ReorderableListView.builder(buildDefaultDragHandles: false, ...)` +
    `ReorderableDelayedDragStartListener` wrapping the grip zone (its
    default hold threshold is Flutter's own `kLongPressTimeout`, ~500ms,
    not re-tuned to the prototype's 300ms — changing that threshold is
    out of scope: it would touch drag *mechanics*, which this task
    explicitly must not rebuild). `FmListRow` takes the row's `index` in
    the backing list and wraps its own grip in
    `ReorderableDelayedDragStartListener` internally, so any page using
    `FmListRow` inside a `ReorderableListView.builder` gets the same
    mechanism for free without re-deriving it.
- **Bounded horizontal swipe "tease"**: dragging horizontally (once
  `|dx| > |dy|` and past an 8px slop) moves the row up to `±56px`
  (prototype `max = 56`), always snapping back on release with an elastic
  "shake" (`mbSwipeTease` CSS animation, `340ms`) — **never** bound to any
  action (no delete/complete happens from this swipe, unlike an
  Item/Category row's swipe).
  - Flutter port: **preserved unchanged** — this is `lib/pages/
    lists_home_page.dart`'s pre-existing `_SwipeTeaseRow` private widget
    (max offset `48px`, not `56px` — a pre-existing, already-shipped
    minor deviation from the prototype's `56px`, not something this task
    introduces or corrects, since touching it would mean rebuilding
    working drag/gesture mechanics the task says not to touch). It
    continues to wrap `FmListRow` from the page rather than being folded
    into the design-system component, since it has no visual anatomy of
    its own — it's purely a gesture behavior applied to whatever child
    it's given.

## 4. Drag & drop semantics

- Reorder is **flat, single-list-of-lists** — there is no grouping/
  category concept for lists (unlike `ItemRow`'s same-category-only
  reorder), so there's no cross-group drop semantics to port at all: "none
  observed in prototype" beyond plain index reordering.
- No auto-scroll logic is present in the prototype's `listRowMove` (it
  only clamps `target` to `[0, lists.length - 1]`); `ReorderableListView`
  provides its own auto-scroll near the viewport edges for free, which is
  a strict improvement over the prototype, not a gap.
- Drop-target feedback: sibling rows between the drag's start and current
  target index shift by `±rowH` with a `.2s cubic-bezier(.2,.8,.2,1)`
  transition (`fgStyle` line 1992) — this is exactly `FmMotion.displace`/
  `FmMotion.displaceCurve`, the same token `FmItemRow` already uses for
  its own sibling-displacement animation; `ReorderableListView` handles
  this displacement internally (its own built-in reorder animation), so
  this token is not additionally wired into `FmListRow` — noted here only
  to confirm the *value* matches what the prototype specifies, in case a
  future custom reorder implementation needs it.

## 5. Data behavior

- Progress ("meta" in the prototype): `${checkedCount}/${totalCount}
  items` when the list has at least one item, else the literal string
  `"Empty"` (`lt ? `${ld}/${lt} items` : 'Empty'`, line 2001). `FmListRow`
  takes `itemCount`/`checkedCount` ints directly rather than a raw string,
  so the page (or a future `ShoppingList` extension) is responsible for
  deriving those the same way `lists_home_page.dart`'s pre-existing
  `_itemCountLabel` already did — this exact `d/t items` / `Empty` string
  format is preserved unchanged, just now built inside the shared
  component.
- Owner badge shown iff `list.owner` is truthy (Flutter model: list is
  shared with this device, but this device does not own it). Shared badge
  shown iff `list.sharedWith.length > 0` (Flutter model: list is shared
  *by* this device with others, i.e. owned + has a `householdId`). No
  mutation happens from rendering either badge; tapping the shared badge
  opens the collaborators view (`openCollabFromRow`) — the owner badge has
  no `onClick` at all in the prototype (non-interactive, confirmed: only
  `sharedBadgeStyle`'s wrapping div has an `onClick` attribute).
- Add-list bar mutation: `addList()` trims the input, no-ops on empty
  (`if (!raw) return`), else creates a new list named `titleCase(raw)` and
  clears the input (`newListName: ''`) — **title-casing happens once, at
  submit time only** (inside `addList()`, called from both the Enter-key
  handler `onNewListKey` and the submit-button's `onClick`) — there is no
  live-as-you-type title-casing and no separate blur handler; confirmed by
  grep across the whole file (`onNewListInput` only ever does
  `setState({ newListName: e.target.value })`, verbatim, no transform).
  `titleCase` itself: `s.trim().replace(/\s+/g,' ').replace(/\b\w/g, c =>
  c.toUpperCase())` — trim, collapse internal whitespace runs to a single
  space, then uppercase the first letter of every word.
  - **Gap fixed, not silently ported**: `lib/pages/lists_home_page.dart`'s
    pre-existing `_commitAdd()` passes the raw trimmed string straight to
    `listRepository.create(raw)` with **no** title-casing at all — a real
    fidelity gap against the prototype. `FmAddListBar` now applies the
    prototype's exact `titleCase` transform before invoking its
    `onSubmit` callback, closing this gap. `ListRepository.create` itself
    is untouched (still takes a plain `String name`), per FR-010 —
    formatting the string is presentation-layer work the new component
    now owns.

## 6. Motion

- Add-bar submit button background: `120ms ease` (see §1's note on the
  duplicate-key resolution) — new tokens `FmMotion.addButtonBg` /
  `addButtonBgCurve`.
- Row settle-after-drag / displacement animations: not additionally
  ported (see §4) — `ReorderableListView` owns this animation internally
  when the pre-existing drag mechanics are preserved unchanged.
- Swipe-tease snap-back: preserved unchanged from `_SwipeTeaseRow`
  (`260ms`, `Curves.elasticOut`) — not part of `FmListRow` itself (§3).

## 7. Feedback loops

- `navigator.vibrate(14)` haptic when a long-press reorder starts, and
  `navigator.vibrate(8)` when a swipe-tease releases — both already ported
  as `HapticFeedback.lightImpact()` calls in `lib/pages/
  lists_home_page.dart`'s existing `onReorderStart`/`_SwipeTeaseRow.
  _onDragEnd`, preserved unchanged.
- Delete → undo toast: out of scope for this piece (already implemented
  in the page via its own inline undo bar, not a design-system component
  built here — no `Toast` component exists yet in this library per
  `design.dart`'s "Status: partial" note).

## 8. Composition

- `FmListRow` contains: `ItemRowDragGrip` (from `list/item_row.dart`,
  reused directly rather than duplicated), a badge painted inline (no
  separate component — same "not independently exported" treatment as
  `ItemRow`'s own checkbox/grip, since no `Badge.prompt.md` exists either).
- `FmAddListBar` contains no other library component (no submit-button
  primitive exists in this library yet — `core/PillButton` is a rounded
  pill, this is a square `10px`-radius icon button, a different shape, so
  it is not reused here).
- `FmListsHomeEmptyState` is a standalone leaf, no composition.
- None of the three trigger a sheet/toast/stepper themselves — those stay
  page-level (`ListActionsSheet`, the undo bar), matching FR-010's
  "presentation layer only" boundary for this piece.

## NEEDS CLARIFICATION / flagged for owner confirmation

1. No screenshot of the Lists Home screen is available locally (per this
   project's README) — all values above trace to the prototype's CSS/JS
   literals, not a visual reference. If any of the derived pixel values
   read wrong on device, that's the first thing to re-check.
2. §2's "no scale/shadow while dragging" deviation — confirm whether
   `ReorderableListView`'s default drag-proxy elevation is an acceptable
   substitute for the prototype's explicit `scale(1.03)` +
   `rgba(0,0,0,.72)` shadow, or whether it should be layered on top
   despite the double-shadow risk.
3. The empty-state copy/style in `lib/pages/lists_home_page.dart` before
   this change ("No lists yet." with a green-underlined period, "Add one
   below to get started.", 36px) did not match the prototype's actual
   Lists Home empty state ("No lists yet" no decoration, "Add your first
   shopping list below.", 26px) — it appears to have been copied from the
   *shopping-list* screen's empty state instead. This extraction corrects
   it to the prototype's real Lists Home copy; flagging in case the
   larger/decorated version was an intentional divergence rather than a
   copy-paste mistake.
