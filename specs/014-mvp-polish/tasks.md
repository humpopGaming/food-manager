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

- [ ] T-SL-01: Add `Category.icon` (nullable) + default/fallback resolution; migrate
      existing stored categories without breaking `json_store` deserialization.
- [ ] T-SL-02: Build `FmCategoryFilterChips` in `lib/design/lists/` (new; not in the old
      library) — "All (N)" + per-category chips, selected state, tap callback.
- [ ] T-SL-03: Wire filter state into `ShoppingListPage._groupedItems()`/`_buildRows()`.
- [ ] T-SL-04: Update `FmCategoryHeader` to accept an optional leading icon.
- [ ] T-SL-05: Add a checkmark glyph to `FmListRow`'s checked state (left of the name).
- [ ] T-SL-06: Build `FmListOptionsSheet` in `lib/design/lists/` (new) — icon+title+
      description rows, red destructive row, replacing the `PopupMenuButton` in
      `ShoppingListPage`.
- [ ] T-SL-07: Rebuild the delete-list confirmation as a centered card component (not
      `AlertDialog`) matching Stitch, reusing the Share List Sheet's scrim standard; no
      confirmation checkbox.
- [ ] T-SL-08: Token pass: swap `Inter`/`JetBrains Mono` for **Plus Jakarta Sans** (source,
      bundle, license file, same pattern as the existing font bundling in
      `tokens/typography.dart`'s header comment); update `FmColorScheme` green/primary
      values to `#3A7D44`/`#52B788`/`#E8F5E9`/`#1E293B` for light theme; flag dark theme at
      the next check-in rather than guessing.
- [ ] T-SL-09: Mark any old `lib/design/` component this screen stops using as
      `@Deprecated` if still referenced elsewhere, or delete if not.
- [ ] T-SL-10: Verify — screenshot Stitch's "Shopping List - Sprout Market" preview and the
      app on `FoodManager_API35`, compare; run `flutter test`.
- [ ] T-SL-11: Check in with user (side-by-side comparison + the dark-mode token open
      question) before merging `app-redesign-shopping-list` into `app-redesign`.
