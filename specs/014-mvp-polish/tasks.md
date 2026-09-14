# Tasks: MVP Polish & App Redesign

This file carries two independent tracks (see `spec.md`): the P1–P3 craft backlog (not yet
broken into tasks here) and the Stitch app redesign, unit by unit. Redesign units are
grouped and reviewed by screen (a screen + its own sheets/popups ship and get checked in
together — see spec.md "Control model").

## Redesign — Screen: Shopping List

**Branch**: `app-redesign-shopping-list` (off `app-redesign`, off `main`).
**Stitch screens covered**: "Shopping List - Sprout Market", "Shopping List - Context Menu
Open", "Delete List Confirmation - Sprout Market". ("Manage Categories", "Customize
Category Sheet", "Share List Sheet", "Edit List Sheet", "Settings", "My Lists" are their
own future screens/units — not in scope here even though some are reachable from this
screen's overflow menu.)

### Gap analysis

**Design elements the app doesn't have yet:**
- **Category filter chip row** under the app bar: "All (N)", then one pill per category
  with an emoji/icon + item count (e.g. "🥦 Produce (4)"), selected chip filled green. The
  current `ShoppingListPage` has no filtering UI at all — every category is always shown,
  grouped. This is new UI *and* new interaction (tapping a chip filters the visible rows to
  that category; "All" shows everything, current default behaviour).
- **Bottom-sheet "List Options" menu** replacing the current `PopupMenuButton` overflow
  menu. Stitch shows a proper sheet: header "LIST OPTIONS" + item count badge, then icon +
  title + one-line description rows (Manage Categories / "Organize & custom aisles", Share
  List / "Invite with 6-digit code", Connect Alexa (badge "VOICE") / "Voice sync &
  additions", Settings / "Row density & preferences"), a divider, then a red Delete List
  row / "Archive or remove permanently". Current menu is a plain native popup with text-only
  items and no icons/descriptions.
- **Delete List confirmation redesigned**: Stitch uses a centered card (not the current
  `AlertDialog`) — red trash icon in a circular wash, "Delete '{list name}'?" title, subtitle
  "Are you sure you want to delete this list? This action cannot be undone.", a filled
  crimson "🗑 Yes, Delete List" button, then a neutral soft pill "Keep List (Cancel)" button
  below it — no checkbox. Per Stitch's own revision history for this screen (read from its
  AI-chat log), the scrim/overlay behind this card should match the Share List Sheet's
  standard, and the obligatory confirmation checkbox was deliberately removed — both
  decisions predate this spec and should be honoured, not re-litigated.
- **Category section header row now shows an icon** per category (e.g. 🥬 for Produce, 🧀
  for Dairy/Bakery/Deli, 🫙 for Pantry) next to the name and item count — current
  `FmCategoryHeader` is text-only, no icon slot.
- **Checked/purchased items show a green checkmark glyph** to the left of the (struck,
  muted) name, not just strikethrough styling — current `FmListRow` strikes the text but has
  no separate checkmark glyph for the checked state.
- Type/color tokens: Stitch specifies a single type family, **Plus Jakarta Sans**, for
  headline/body/label — the app currently bundles **Inter** (body) + **JetBrains Mono**
  (numerals), sourced from the old prototype. Colors: Primary `#3A7D44`, Secondary
  `#52B788`, Tertiary `#E8F5E9`, Neutral `#1E293B` — the app's current `FmColorScheme` green
  values (`#12925A` light / `#1FD07A` dark) don't match. **Open question for next check-in**:
  Stitch's screens are light-background only; the app's `FmColorScheme` has an explicit dark
  theme derived (not sourced) from the old prototype. No dark-mode Stitch screens have been
  seen — dark-mode token values will need an owner decision or a derived-again treatment
  once more of the project is visible.

**Functionality gaps** (beyond visual — needed to make the above real, not a shell):
- Category filtering by chip tap (state: selected category id or "all"; filters the grouped
  rows already computed by `_groupedItems()`).
- A per-category icon/emoji needs a data source — likely a new field on `Category` (e.g.
  `icon`), since none exists today. Needs a default/fallback for categories with none set
  (existing categories created before this feature).
- List Options sheet needs the "row density & preferences" entry point — this already
  exists today (`Settings` menu item does the same job); it's a copy/grouping change, not
  new functionality.

### Tasks

- [x] T-SL-01: ~~Add `Category.icon`~~ — descoped: a name-keyword emoji lookup
      (`categoryIconFor` in `category_header.dart`) is used instead of a persisted field,
      since a real user-chosen icon belongs to the not-yet-redesigned Customize Category
      Sheet screen (Stitch's own chat history already anticipates it: "100 icons the user
      can choose").
- [x] T-SL-02: Built `FmCategoryFilterChips` in `lib/design/lists/` — "All (N)" + per-category
      chips (built on the existing generic `FmChip`), selected state, tap callback.
- [x] T-SL-03: Wired filter state (`CategoryFilter`) into `ShoppingListPage._groupedItems()`.
- [x] T-SL-04: `FmCategoryHeader` accepts an optional leading icon.
- [x] T-SL-05: ~~Add a checkmark glyph~~ — already existed: `FmListRow`'s checkbox already
      fills green with a checkmark glyph when `checked`, no change needed.
- [x] T-SL-06: Built `FmListOptionsSheet` in `lib/design/lists/` — icon+title+description
      rows, badge support (Alexa/"VOICE"), a separated destructive row, replacing
      `ShoppingListPage`'s `PopupMenuButton`.
- [x] T-SL-07: Rebuilt the delete-list confirmation as `FmDestructiveConfirmDialog` (centered
      card, `lib/design/overlays/`) — icon, title, message, filled crimson confirm, neutral
      cancel pill, no checkbox. Scrim: `showDialog`'s default `barrierColor` already matches
      `showFmBottomSheet`'s default, so no explicit override was needed.
- [x] T-SL-08: Bundled **Plus Jakarta Sans** (Google Fonts OFL, variable weight) alongside
      Inter/JetBrainsMono; `FmTypography.bodyFontFamily` now Plus Jakarta Sans. Updated
      `FmColorScheme.light()`'s `textPrimary` (→ Neutral `#1E293B`) and `greenMuted` (→
      Tertiary `#E8F5E9`). **`green` itself intentionally left unchanged** — Stitch's Primary
      (`#3A7D44`) and Secondary (`#52B788`) each satisfy only one of two conflicting roles
      this one token plays across ~40 call sites (WCAG-test-verified both ways); splitting it
      needs an owner decision + a wider audit than this screen. Dark mode: dropped per
      2026-09-14 check-in (Stitch is light-only) — `FmColorScheme.dark()`/`FmAppTheme.dark()`
      code is left in place (Widgetbook/preview still use it) but not maintained against new
      values.
- [x] T-SL-09: Nothing to deprecate — the replaced `PopupMenuButton`/`AlertDialog` were
      inline widgets in `ShoppingListPage`, not exported library components with other
      callers.
- [x] T-SL-10: Verified on `FoodManager_API35` (2026-09-14): fresh install, added an item
      (AI categorisation still works, "Sorted into Produce"), category filter chips render
      with live counts and icons, List Options sheet matches Stitch (icons/descriptions/
      VOICE badge/destructive row), delete confirmation card matches Stitch and the full
      delete→pop-to-Lists-Home flow completes correctly. No crashes anywhere in the flow.
      `flutter test`: 576 passed; `flutter analyze`: no new issues.
- [x] T-SL-11: Checked in with user (2026-09-14). Decision: split `green` into two tokens
      now (`green` = Stitch Primary `#3A7D44`, `greenFill` = Stitch Secondary `#52B788` —
      see `colors.dart`). Applied, `chip.dart`/`toast.dart` updated, `flutter test`: 576
      passed. Ready to merge `app-redesign-shopping-list` into `app-redesign`.
