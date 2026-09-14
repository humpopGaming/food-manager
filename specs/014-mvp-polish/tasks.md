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
- [ ] T-SL-14: Restyle `FmListRow` to Stitch's card look. Check for other current callers
      (`CategoryManagementPage` per spec 010) before changing shared visuals — that page
      isn't redesigned yet, so changes here may need a variant/flag rather than a blanket
      restyle.
- [ ] T-SL-15: Restyle `FmAddItemBar` to Stitch's rounded-pill look.
- [ ] T-SL-16: Group each category's rows inside a bordered/rounded card container matching
      Stitch, instead of one flat divided list.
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
- [ ] T-SL-18: Re-verify on `FoodManager_API35` — this time actually compare the light
      background/full visual layout against the Stitch screenshot, not just that new
      components render without crashing. `flutter test` must still pass.
- [ ] T-SL-19: Check in with user with the real side-by-side comparison before merging
      `app-redesign-shopping-list-visuals` into `app-redesign`.
