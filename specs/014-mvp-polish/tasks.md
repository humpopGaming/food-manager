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
      passed. Merged `app-redesign-shopping-list` into `app-redesign` (2026-09-14).

## Redesign — Screen: Shopping List, Round 2 (visual pass)

**Branch**: `app-redesign-shopping-list-visuals` (off `app-redesign`). Round 1 (above)
built new functionality and components but did not reskin the screen itself — user caught
this 2026-09-14: "you have some elements but not the full page." This round finishes it.

**2026-09-15: round 2 itself was caught not matching the real Stitch mockup** — it was built
from a single compressed screenshot rather than Stitch's actual generated HTML/CSS (the
`stitch` MCP server wasn't connected yet at the time). It is now — see
`STITCH-HANDOVER.md` in this same folder for the precise, source-verified diff between what
round 2 built and what Stitch actually specifies, and a prioritized fix list. Read that
before touching this screen further; T-SL-12 through T-SL-19 below are kept as a historical
record of round 2's own (partly incorrect) reasoning, not a description of the current
correct target.

### Why round 1 fell short (read before starting)

The app has **two parallel theme/token systems**, and round 1 only touched one of them:
- `lib/theme.dart` — `AppColors` (hardcoded dark "mint-green brutalist" palette, ported from
  the old MAUI XAML) + `buildAppTheme()`. **This is what's actually wired into `main.dart`**
  and what `ShoppingListPage`'s own `Scaffold`/`AppBar` use directly (`AppColors.appBackground`
  etc.) — this is why the emulator screenshots in round 1 still showed a black background
  even after `FmColorScheme.light()`'s values were updated to Stitch's colors.
- `lib/design/` — `FmColorScheme`/`FmAppTheme` (the newer design-system tokens, updated to
  Stitch values in round 1) + `Fm*` components (`FmListRow`, `FmCategoryHeader`, etc.), which
  read colors via `context.fmColors`. **Not attached to the app's real `ThemeData`** — when
  rendered without an explicit `Theme` ancestor providing the `FmColorScheme` extension,
  `context.fmColors` silently falls back to `FmColorScheme.dark()` (see the fallback comment
  on that extension in `colors.dart`).
- Round 1's new components (chips, sheet, dialog) mostly read `context.fmColors`, so they
  picked up the new *light* values correctly wherever they happened to render against
  whatever theme was ambient — but the page's own chrome (Scaffold background, AppBar) still
  uses raw `AppColors.*` constants, completely independent of either theme, so it stayed dark.

**Do not flip `main.dart`'s global theme to `FmAppTheme.light()`** — other pages (Lists Home,
Category Management, Settings, etc.) aren't redesigned yet and rely on the dark
`AppColors`/`buildAppTheme()` look; a global flip would reskin the whole app in one page's
branch, breaking "one page at a time." Instead, scope it: wrap `ShoppingListPage`'s own
`Scaffold` in `Theme(data: FmAppTheme.light(), child: ...)` so only this screen renders
light, and stop reading `AppColors.*` directly in this file — read `context.fmColors`
instead (now that the `Theme` ancestor makes it resolve to the real light values instead of
falling back to dark). Every other page keeps working exactly as before.

### Remaining gaps (from the 2026-09-14 comparison)

1. **Page theme**: per above — scope `FmAppTheme.light()` to this page, stop using
   `AppColors.*` in `shopping_list_page.dart`.
2. **App bar**: Stitch shows a branded header — a shopping-bag/logo glyph, a small
   "SPROUT MARKET" eyebrow label, and "My Lists" as the title (see the reference screenshot
   below). Current `AppBar` is just `Text(widget.list.name)`. Note: "Sprout Market" is
   Stitch's own placeholder branding for its demo store — carry over the *structure*
   (logo + eyebrow + title), not the literal brand text; use the real list name and the
   app's own identity, flag if unsure which.
3. **Item rows**: `FmListRow` itself needs restyling to Stitch's card look (rounded corners,
   subtle shadow/border per row, different internal spacing) — round 1 only added an icon to
   the category *header*, not the item rows.
4. **Add-item bar**: `FmAddItemBar` needs restyling to Stitch's rounded-pill input + stepper
   look (currently a plain rectangular bar).
5. **Category sections**: Stitch groups each category's rows inside a bordered/rounded card
   container; the app still renders one flat, divided list with header dividers only.
6. **Bottom nav bar**: Stitch's Shopping List screen shows a 4-icon tab bar (list / fridge /
   recipes / settings) *inside* the screen. Check how this maps to the app's actual
   navigation — `main.dart` already has a 3-tab `NavigationBar` + `IndexedStack` at the
   *app* level (not per-screen). Figure out whether Stitch's bar is meant to replace/inform
   that existing nav or is specific to this mockup, before building anything — this is a
   genuine open question, not a straightforward restyle.

### How to get Stitch reference images again (MCP was never connected this session)

The `stitch` MCP server was never connected in this session — all Stitch inspection so far
went through a manually-driven browser instead:
- `/browse` skill → gstack's own headless-with-handoff browser (no Aside on this Windows
  machine). `$B handoff "<reason>"` opens a real visible window; ask the user to sign in to
  Stitch there, then `$B resume`.
- The Stitch project is real DOM inside an iframe (not a flat canvas image) — `$B frame @c1`
  (or whatever ref the top-level `snapshot -C` shows for the iframe) switches context into
  it; from there `$B click "text=<screen name>"` selects a screen on the canvas, and
  `$B screenshot --viewport <path>` captures it. Zoom level (bottom-right "NN%" control)
  matters a lot for legibility — the reference screenshot below was captured at 91%.
- **Export panel** (select a screen → the "Export" button): offers AI Studio, Figma, MCP,
  Netlify, Lovable, Bolt, **.zip**, **Code to Clipboard**, Project Brief. Selecting *all*
  screens (Ctrl+A) disables the MCP option — MCP only works with one/a few screens selected.
  Code-to-Clipboard's actual clipboard write couldn't be verified working via the automated
  browser (`navigator.clipboard.readText()` timed out — likely a permissions prompt the
  automation can't answer); `.zip` was never tried. Screenshots remain the reliable method.
- Never trigger an actual export/build action without the user's go-ahead (sends their data
  to a third-party service under their account).
- A saved reference screenshot of the exact target screen (Shopping List, incl. the Delete
  Confirmation card and List Options sheet, at 91% zoom) is already sitting at
  `.gstack/browse-reports/stitch-check/screenshots/after-copy.jpg` in the repo working tree
  — start there before re-driving the browser, it may still be current.

### Emulator verification gotcha (cost real time in round 1)

`adb shell input tap X Y` needs **native device pixel coordinates** (`adb shell wm size`,
e.g. `1080x2400` on `FoodManager_API35`), not the coordinates implied by a screenshot you're
*looking at* if that screenshot was displayed to you at a scaled-down size — eyeballing
tap targets from a scaled preview caused several mis-taps in round 1. Instead, after each
screenshot, run `adb shell uiautomator dump /sdcard/d.xml && adb pull /sdcard/d.xml <local>`
and read the exact `bounds="[x1,y1][x2,y2]"` for the element you want to tap, then tap its
center — reliable every time.

### Tasks

- [x] T-SL-12: Scoped `FmAppTheme.light()` to `ShoppingListPage` via a local `Theme` +
      `Builder` wrapper around its `Scaffold`; every color in the file now reads
      `context.fmColors` instead of `AppColors.*`. Threaded that `Builder`'s `BuildContext`
      explicitly through `_progressBar`/`_bodyForSize`/`_buildRowWidget`/`_itemRow`/
      `_checkedItemRow`/`_checkedSectionHeader`/`_toastOrUndoBar` — these are plain Dart method
      calls (not widget `builder:` callbacks), so `context.fmColors` inside them would
      otherwise resolve against the State's own (ambient, still-dark) `context`, above the new
      `Theme`, and silently fall back to `FmColorScheme.dark()` per that extension's fallback.
      `flutter analyze`: no issues. `flutter test`: 576 passed — no other page's look changes
      (they don't reference this file).
- [x] T-SL-13: Restyled the app bar to Stitch's branded header structure via a new
      `_brandedTitle` helper: a 32×32 rounded-square `green`-filled badge (`Icons.eco`,
      approximating Stitch's leaf/basket "Sprout Shopping Logo" mark), then an eyebrow
      ("FOOD MANAGER", the app's own identity — from `AndroidManifest.xml`'s
      `android:label`, not Stitch's "SPROUT MARKET") above the real list name (not Stitch's
      literal "My Lists" — this screen shows one specific list, and Stitch's own screen name
      confirms "My Lists" there was itself just placeholder text, not a screen-specific
      requirement). Default `AppBar` back button kept (not in Stitch's canvas mockup, but
      needed for real push navigation from Lists Home). `flutter test`: 576 passed.
- [x] T-SL-14: Restyled `FmListRow` via a new opt-in `cardStyle` flag (default `false`) —
      `CategoryManagementPage` (spec 010) also renders `FmListRow` and isn't redesigned yet,
      so it keeps the original flat left-accent-stripe/bottom-divider look; only
      `ShoppingListPage` passes `cardStyle: true`. Rounded corners (`FmRadius.card`, 12px)
      + subtle border/shadow (`FmShadow.card`, new — same offset/blur as `DESIGN.md`'s
      "Cards / grouped rows" shadow, neutral tint instead of its warm one) + an 8px gap
      below, replacing the left green stripe + bottom divider. Checked-with-user
      2026-09-14: `DESIGN.md`'s own item-row spec is flat/shadow-less and directly conflicts
      with this — user confirmed follow Stitch (this track's established precedent from
      round 1's color/font choices) over `DESIGN.md` here too.
- [x] T-SL-15: Restyled `FmAddItemBar` — name/qty fields to a 20px radius (large but not a
      true stadium pill, which would clip the floating "Name"/"Quantity" label sitting at
      `left:12,top:8`), submit button to a true circle (`FmRadius.pill`, no label to clip).
      `DESIGN.md` explicitly unifies the add-item field and submit button at one flat `md`
      (12px) radius ("corrects the old pill-shaped submit button") — the opposite of this
      task's own wording; kept following Stitch/the task per the same standing decision.
- [x] T-SL-16: Grouped each category's rows inside a bordered/rounded "tray" — implemented
      per-row (not one shared container: `FmReorderableRowList` is a plain `ListView.builder`,
      no nesting), each row drawing its own slice of the tray's left/right border (header
      also top+radius via `FmRadius.cardOuter` 16px, last item also bottom+radius); shared
      inset/border color and no vertical gap between slices makes them read as one
      continuous box. `clipBehavior: Clip.antiAlias` on the top/bottom pieces stops
      `FmCategoryHeader`/`FmListRow`'s own square-cornered backgrounds from painting over the
      rounded corners. Verified on emulator: floating item cards (T-SL-14) sit cleanly inside
      each category's tray, no visual conflict between the two nested treatments.
- [x] T-SL-17: Resolved with the user (2026-09-14): build the 4-tab app shell now, in this
      branch. Flagged first that main.dart's own doc comment shows there is currently NO
      persistent bottom nav at all (a prior removal — "a single Navigator stack rooted at
      Lists Home... replacing the old fixed 3-tab bottom navigation" — CLAUDE.md's "3-tab
      NavigationBar" description is stale) — so this is "add a new app-shell", not "swap 3
      tabs for 4". User chose to do it anyway. Built `RootShellPage`
      (`lib/pages/root_shell_page.dart`): a `Scaffold` with `IndexedStack` (List/Fridge/
      Recipes/Settings) + `NavigationBar`, now `main.dart`'s `home:` (was `ListsHomePage`
      directly). No nested per-tab `Navigator`s — each tab's root page still pushes onto the
      app's one `Navigator`, which covers the shell full-screen and reveals it again on pop,
      same tab still selected. `FridgePage`/`RecipesPage` (new) are "Coming soon" placeholders
      per user's choice, not real features. `Settings` tab reuses the existing `SettingsPage`
      (also still reachable via a list's List Options sheet — both entry points show the same
      widget, no conflict). Verified on `FoodManager_API35`: all 4 tabs switch correctly,
      Settings renders real content, back-navigation from a pushed `ShoppingListPage` returns
      to the shell with the same tab selected. `flutter analyze`: no new issues. `flutter
      test`: 576 passed (no test pumps `FoodManagerApp`/`MaterialApp(home:)` directly, so
      nothing exercises this wiring at the unit-test level — only the emulator check does).
- [x] T-SL-18: Re-verified on `FoodManager_API35` (2026-09-14) — fresh screenshots, not just
      "renders without crashing": light background/app bar/filter chips/category trays/item
      cards/add bar all confirmed against the Stitch reference and each other; checked an
      item (moves to the collapsed checked section, green check + strikethrough, still
      card-styled); confirmed `CategoryManagementPage` is untouched (still the old dark, flat,
      left-accent-stripe look — `cardStyle` default `false` holds). `flutter test`: 576
      passed.
      **New gap found, out of this round's scope**: the List Options sheet and the Delete
      List confirmation (both opened *from* the now-light `ShoppingListPage`) still render
      fully dark — `showFmBottomSheet`/`showFmDestructiveConfirmDialog` insert their content
      into the app-root `Navigator`'s `Overlay`, which sits *above*, not inside,
      `ShoppingListPage`'s own local `Theme(FmAppTheme.light())` wrapper (see T-SL-12's
      commit) — no `BuildContext` fix threads around that, since the overlay route isn't a
      structural descendant of the wrapper regardless of which context requests it. Same
      likely applies to every other sheet/dialog this page can open (Share List, Collaborators,
      Edit Item). Not fixed here — round 2's stated scope was the page itself
      (`shopping_list_page.dart`'s own chrome/rows/add-bar), not its modals; re-theming every
      sheet is a distinct, comparably-sized effort of its own. Flagging for T-SL-19.
- [x] T-SL-19: Checked in with user (2026-09-14) — see chat for the full back-and-forth,
      including two design-source-of-truth conflicts (`DESIGN.md` vs. Stitch, both resolved as
      "follow Stitch" per user) and the nav-bar scope escalation (T-SL-17, resolved as "build
      it now"). Flagged the T-SL-18 sheet/dialog theming gap above as a known follow-up, not
      fixed in this round.

## Redesign — Screen: Shopping List, Round 3 (real-Stitch-source fidelity pass)

**Branch**: `app-redesign-shopping-list-visuals` (same as round 2 — this is a correction
pass on it, not a new branch). See `STITCH-HANDOVER.md` in this folder for the full,
source-verified diff this round implements — round 2 above was built from a compressed
screenshot, not Stitch's real generated HTML/CSS, and (per that doc) had several concrete
mismatches. Confirmed the `stitch` MCP server connected and pulled the real
`shopping-list.html`/`context-menu.html`/`delete-confirm.html` before starting.

**Two decisions checked in with the user before implementing (2026-09-15):**
1. **App bar title is the literal static string "My Lists"**, matching Stitch exactly, not
   this list's own name.
2. **No back arrow.** `ShoppingListPage` is no longer pushed onto the app `Navigator` from
   `ListsHomePage` — it's now `RootShellPage`'s own tab-0 content (swapped in place of
   `ListsHomePage` once a list is opened), so the bottom nav bar stays visible. The "My
   Lists" bottom-nav tab (tapped again) or the Android back gesture both return to Lists
   Home, per the user's own words: "pressing the 'my lists' button on the bottom nav bar
   will take them back to the list of shopping lists". `ShoppingListPage`/`ListsHomePage`
   both take an optional callback (`onDeleted`/`onOpenList`) that, when null, falls back to
   their original push-based behavior — existing tests that push either page standalone
   needed no changes as a result.

- [x] Fixed the T-SL-18 sheet/dialog dark-theming gap: `showFmListOptionsSheet` and
      `showFmDestructiveConfirmDialog` now wrap their content in
      `Theme(data: FmAppTheme.light(), child: ...)` directly (both are only ever called from
      `ShoppingListPage`, so this doesn't touch `ListsHomePage`'s own intentionally-dark
      sheets, e.g. its collaborators sheet, which call `showFmBottomSheet` directly).
- [x] Added the real Stitch M3 color tokens to `FmColorScheme` (`primary`, `onPrimary`,
      `secondaryContainer`, `onSecondaryContainer`, `surfaceContainerLowest`,
      `surfaceContainerLow`, `surfaceContainer`, `onSurface`, `onSurfaceVariant`, `outline`,
      `outlineVariant`, `errorContainer`) with exact hex values from the real
      `shopping-list.html`'s Tailwind config. Corrected `green`'s light value from `#3a7d44`
      (actually Stitch's `primary-container`) to the real `primary` `#1f642e`, and `red` from
      a derived `#D8293F` to Stitch's real `error` `#ba1a1a`.
- [x] Category header (`category_header.dart`): removed the forced uppercase and the green
      bottom rule (neither exists in the real markup); the label is title case now. Wrapped
      the leading emoji in a small rounded-square badge. Wired `count` (previously computed
      but never passed by the page) as a "N items" pill instead of a bare mono number.
      Updated `FmTypography.categoryHeader` (18px/600, was 13px/700/letter-spaced — sized for
      the uppercase look this round removes) and `categoryHeaderCount` (plain body font, was
      mono) to match.
- [x] Item row (`list_row.dart`): checkbox is now a filled `rounded-lg` square (idle =
      `surfaceContainer`, checked = `secondaryContainer` fill + `onSecondaryContainer` glyph),
      not a bordered/transparent box filled with the brand green. Qty renders as a colored
      pill badge next to the name instead of plain trailing text.
- [x] Removed the entire T-SL-16 per-category "tray" bordering mechanism
      (`_categoryTrayTop`/`_categoryTraySide`/`_categoryTrayBottom`, the `isLastInCategory`
      corner-dispatch) from `shopping_list_page.dart` — confirmed against the real markup that
      no such shared border/box exists; categories are separated by plain gap spacing only.
      Simplified `_HeaderRow`/`_ItemRow`/`_buildRows` accordingly.
- [x] Rebuilt `FmAddItemBar` (`add_item_bar.dart`) as a floating "dock" — a `rounded-2xl`
      card with a visible border and shadow, hovering over the bottom of `ShoppingListPage`'s
      own body (via a `Stack`/`Positioned`, not the page's `Column` flow) — replacing round
      2's pill-shaped bar-flush-to-the-bottom-edge design, which (per `STITCH-HANDOVER.md`
      §2.5) didn't match Stitch either. Single input field with placeholder text (no floating
      "Name" label), a compact inline `− [n] +` stepper, and a `rounded-xl` (not circular)
      submit button. Every `fm-add-item-bar-*` `Key` kept unchanged, so `add_item_bar_test.dart`
      needed no changes.
- [x] Chip (`chip.dart`, shared by `FmCategoryFilterChips` and the edit-item-sheet unit
      chips): unselected state now uses a subtle drop shadow instead of a border, matching the
      real markup's `shadow-sm`.
- [x] List Options sheet (`list_options_sheet.dart`): each row's leading icon now sits in its
      own colored rounded-square badge (destructive row: an error-tinted badge), not bare.
- [x] `root_shell_page.dart`: bottom-nav labels corrected to "My Lists"/"Pantry & Fridge" (were
      "List"/"Fridge"); selected-tab indicator retinted to the real `secondary-container/60`
      pill-behind-icon-only color. Plus the nav-model rework described above.
- [x] Progress bar (`shopping_list_page.dart`): track/fill corrected to
      `surfaceContainerLow`/`secondaryContainer` (was `border`/`green`) per the real markup —
      found while re-reading `shopping-list.html` directly for this round, not itself called
      out as a named gap in `STITCH-HANDOVER.md`.
- [x] **Deferred, flagged rather than silently done**: Stitch's real generated PNG logo
      (`projects/5506409629029201803/screens/c2599b67fa9f4514b959f2c433e3d9cb`, "Sprout
      Shopping Logo") is not bundled — `_brandedTitle` keeps the existing code-drawn
      `Icons.eco` glyph. Bundling a Google-hosted generated asset into the repo needs an
      explicit user go-ahead, not made here.
- [x] `flutter analyze`: no new issues. `flutter test`: all 577 tests passed (updated
      `chip_test.dart`, `category_header_test.dart`, `list_row_test.dart` for the token/shape
      changes above; updated `shopping_list_page_title_test.dart`,
      `lists_home_page_navigate_test.dart`,
      `shopping_list_page_local_only_list_offline_test.dart`,
      `shopping_list_page_category_reorder_reflects_test.dart`,
      `shopping_list_page_recategorise_via_edit_sheet_test.dart`, and
      `shopping_list_page_reorder_test.dart` for the static "My Lists" title and title-case
      category labels; added `root_shell_page_navigate_test.dart` for the new tab-swap nav
      behavior).
- [x] Re-verified on `FoodManager_API35` (2026-09-15): built + installed
      `deploy/deploy-flutter.ps1`, screenshotted Lists Home (untouched, still dark — correct),
      the Shopping List screen (light, static "My Lists" title, green eyebrow, title-case
      category headers with icon badge + "N items" pill, filled-square checkbox, qty pill,
      no per-category tray borders, floating add-item dock), the List Options sheet (now
      renders light with icon badges — T-SL-18 gap confirmed fixed), and the Delete List
      confirmation (also now light, matches `delete-confirm.html`'s structure). Also verified
      live: tapping a list keeps the bottom nav visible, and tapping "My Lists" again returns
      to Lists Home with the list intact (cancelled the delete-confirm dialog rather than
      confirming, to leave the emulator's test data alone).
      **Found and fixed one real bug during this pass**: the add-item dock's compact stepper
      still used the old up/down chevron glyphs instead of Stitch's plain "−"/"+" — the
      buttons had been laid out in the new horizontal `− [n] +` arrangement but the
      `_ChevronCaretPainter` was left in place from the old vertical layout. Replaced with a
      `_MinusPainter` (reusing `_PlusPainter` for the increment side); `add_item_bar_test.dart`
      and the full suite still pass. `flutter test`: 577 passed.
