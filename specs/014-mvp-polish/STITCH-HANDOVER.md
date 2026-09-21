# Handover: Google Stitch redesign — permanent status document

**This is the living, permanent handover for the Stitch-fidelity redesign work on
`app-redesign-shopping-list-visuals` (or a follow-up branch).** It is meant to be the *only*
document a brand-new session needs — point a fresh agent at this file and it should have
everything required to verify MCP access, pick up (or continue) a screen, and know what's
already done vs. still open. Keep it current: whenever a screen's work finishes or the user
names a new screen to tackle, update this file in the same session (see **§0 Process
contract** below) rather than leaving it stale for the next reader.

**Do not re-litigate the DESIGN.md-vs-Stitch decision.** Early rounds already checked in with
the user twice on "Stitch vs `DESIGN.md`" conflicts (row shadows, add-bar radius) and the user
said follow Stitch both times — see `tasks.md`'s T-SL-14/T-SL-15 entries. Treat that as
settled; this doc is about Stitch-fidelity, not re-opening the DESIGN.md question.

**Do not re-litigate the nav model either.** §2.1's old "flag to the user" instruction is
resolved: the app bar title is the static string "My Lists" (no back arrow), and
`ShoppingListPage` is now `RootShellPage`'s tab-0 content — the "My Lists" bottom-nav tab (or
Android back) returns to Lists Home. This is implemented and tested
(`root_shell_page_navigate_test.dart`). Don't reopen it.

## 0. Process contract — read this first, every session

1. **On pickup**: read this whole file, then jump straight to **§5 Status board** to see what's
   done, what's in progress, and what's not started. If the user named a specific screen when
   they invoked you, find it in §5's table and read that screen's section. If they didn't name
   one and nothing is marked "in progress", **ask them which screen to work on next** (use
   §5's table of not-yet-started screens as the menu) before writing any code.
2. **Before writing code for a screen**: re-verify the `stitch` MCP connection (§1) and
   re-download that screen's HTML fresh (`mcp__stitch__get_screen` → `curl` the
   `htmlCode.downloadUrl`) — diff it against any cached copy in
   `.gstack/browse-reports/stitch-check/html/`. Screens can change; don't trust a stale cache
   or a prior session's summary of the markup without re-checking.
3. **When a screen's work is verified done** (tests pass, verified live on
   `FoodManager_API35` per the repo's Definition of Done): update this file — mark the screen
   RESOLVED in §5's table with the date and a one-paragraph summary of what changed, fold any
   now-irrelevant "recommend doing X" language into a past-tense "did X" note, and **then ask
   the user which screen to work on next**. When they answer, update §5's status board to mark
   that screen "in progress" and set up MCP access for it (re-verify connection, re-download
   its HTML into the cache directory) so the *next* session (or your own continuation) can
   start immediately without re-discovering anything. Do this update-the-doc step even if the
   same session immediately continues into the next screen — the file must reflect current
   reality at all times, not just at hand-off.
4. **Never mark a screen RESOLVED without live emulator verification** — see the repo's
   `CLAUDE.md` Definition of Done. A code change that merely "should match" the HTML is not
   done until it's been screenshotted/observed running on `FoodManager_API35`.

## 1. How to access the real Stitch source (MCP)

The `stitch` MCP server is already configured **at the user level** (works in every
project, not just this repo) and was connected and working when this doc was written:

```
$ claude mcp list
stitch: https://stitch.googleapis.com/mcp (HTTP) - ✔ Connected
```

If a future session shows it disconnected or missing, re-add it (ask the user for the API
key — do not invent one or ask them to paste it into a file you'll commit):

```
claude mcp add-json stitch '{"type":"http","url":"https://stitch.googleapis.com/mcp","headers":{"X-Goog-Api-Key":"<key>"}}' -s user
```

Once connected, the tools are deferred — load them with `ToolSearch` first, e.g.:

```
ToolSearch(query: "select:mcp__stitch__list_projects,mcp__stitch__get_project,mcp__stitch__list_screens,mcp__stitch__get_screen")
```

Then:
1. `mcp__stitch__list_projects` (filter `view=owned`) — the project is named **"Food
   manager"**, id `5506409629029201803` (resource name
   `projects/5506409629029201803`). Note: the Stitch web UI itself may show a different
   *project title* at the top of the canvas ("FreshList Shopping App" was seen in an earlier
   browser-driven session) — trust the `list_projects` id/title over any UI label you saw
   previously; project titles can be renamed independently of the id.
2. `mcp__stitch__list_screens` with `projectId: "5506409629029201803"` — returns every
   screen with a `downloadUrl` for its real generated HTML (`htmlCode.downloadUrl`) and a
   `downloadUrl` for a PNG screenshot (`screenshot.downloadUrl`).
3. **Download the HTML, don't just read the screenshot.** `curl -sL "<downloadUrl>" -o
   screen.html` gets the literal Tailwind/HTML Stitch generated — exact hex colors, spacing,
   radii, font sizes, icon names, all of it. This is dramatically more precise than eyeballing
   a screenshot. The HTML is a single very long line — `fold -w 200 screen.html >
   screen-wrapped.txt` before grepping/reading it.

**Full screen catalog** (`mcp__stitch__list_screens`, re-enumerated 2026-09-15 — see §5 for
which of these are in scope / done / not started). Project `5506409629029201803`, all mobile
(390-780px wide) unless noted. Non-UI entries (app-icon generation prompts, the 100-icon
reference sheets, the food-illustration reference sheet, desktop-duplicate screens) are
omitted here — they're art-generation prompts/reference sheets, not app screens to redesign
against:

| Title | Screen resource name |
|---|---|
| Shopping List - Sprout Market | `projects/5506409629029201803/screens/1a4df6c900bc4bd1ad83c2d8e004182d` |
| Shopping List - Context Menu Open | `projects/5506409629029201803/screens/947067c7acd14f96999a5224735184f9` |
| Delete List Confirmation - Sprout Market | `projects/5506409629029201803/screens/bec6b4165da8479080f172a6274a8ee2` |
| My Lists - All Lists Directory | `projects/5506409629029201803/screens/eaac8d08f8934973a924d2ce04a8b7ad` |
| Edit List Sheet - Sprout Market | `projects/5506409629029201803/screens/5205327a343943c2a9318c91f4d41268` |
| Share List Sheet - Sprout Market | `projects/5506409629029201803/screens/6eda1b2883dc4dbcbaa0f1c870c48b06` |
| Manage Categories - Sprout Market | `projects/5506409629029201803/screens/4e4c2bf61e5344fdbab697bb548d61fb` |
| Customize Category Sheet - Sprout Market | `projects/5506409629029201803/screens/51e3b17aa09f4abe9ea3a0ada75ae1ec` |
| Settings - Sprout Market | `projects/5506409629029201803/screens/d78111fbc5874f6c8d9066d3d2cc3ce9` |
| Coming Soon - Pantry & Recipes | `projects/5506409629029201803/screens/8672e23503b141f5844b9d4f80a23555` |
| Sprout Shopping Logo (48px asset, SVG) | `projects/5506409629029201803/screens/c2599b67fa9f4514b959f2c433e3d9cb` |
| Sprout Market Shopping & Grocery App (unclear scope — check before use) | `projects/5506409629029201803/screens/03bb631af7b446958532a9834a40a3cb` |
| Edit Item Drawer - Sprout Market | `projects/5506409629029201803/screens/63c40eb30032441a80aba60d59a8ecd2` |
| Shopping List - Swipe to Delete & Undo Toast | `projects/5506409629029201803/screens/1087dfc3f8964a08bd0404f981a2d1e1` |

**Catalog re-enumerated again 2026-09-15 (round 6)**: `mcp__stitch__list_screens` returned one
title not in the table above at the time — "Edit Item Drawer - Sprout Market" — confirming
screens really do get added to this project mid-stream, exactly as this section already warned.
Added its row above; see §5/§7 for where it stands.

Downloaded copies of the original screens' HTML + screenshots are already saved in this
repo (gitignored working-tree scratch, not committed) at
`.gstack/browse-reports/stitch-check/html/{shopping-list,context-menu,delete-confirm,share-list,edit-item-drawer}.html`
and matching `.png` screenshots, plus `*-wrapped.txt` fold'd copies. Re-download any screen
(including ones not yet cached) with the same pattern: `mcp__stitch__get_screen` → `curl -sL
"<htmlCode.downloadUrl>" -o html/<slug>.html`.

**Re-verified 2026-09-15**: re-fetched both `context-menu.html` and `delete-confirm.html` via
`mcp__stitch__get_screen` and `diff`'d each byte-for-byte against its cached copy — **both
identical, unchanged**. The MCP connection is confirmed live and stable; no need to re-add the
server next session, just re-download if the local scratch files are gone (they're gitignored,
so a fresh clone/worktree won't have them).

**Important caveat found while doing this**: Stitch's own screens are **not internally
consistent**. `shopping-list.html` and `context-menu.html` share one Material-3-ish Tailwind
token system (`primary`, `on-surface`, `surface-container-*`, etc. — see §2). But
`delete-confirm.html` was generated with a *completely different* raw-Tailwind palette
(`bg-white`, `rose-600`, `slate-100`, a literal `#f8faf7` background) and no shared tokens at
all. Don't assume one unified palette across every screen — check each screen's own
`<script id="tailwind-config">` (or lack thereof) before porting colors.

## 2. Ground truth: the "Shopping List - Sprout Market" screen

Tailwind config extracted from `shopping-list.html`'s `<script id="tailwind-config">`:

```
primary:            #1f642e   (NOT #3a7d44 — that hex is "primary-container", a secondary tone)
primary-container:  #3a7d44   (what round 2's FmColorScheme.light().green is currently set to)
on-primary:          #ffffff
background/surface: #f9f9ff
surface-container-lowest: #ffffff   (item-row card fill)
surface-container-low:    #f0f3ff
surface-container:        #e7eeff
on-surface:          #111c2d   (not the app's #1E293B)
on-surface-variant:  #40493f
secondary:           #006c48
secondary-container: #92f7c3   (checked checkbox fill)
on-secondary-container: #00734d (checked checkbox glyph/icon color)
error:               #ba1a1a
error-container:     #ffdad6
outline:             #707a6e
outline-variant:     #c0c9bc
```

Radius scale (Tailwind `borderRadius` extend): `DEFAULT 4px`, `lg 8px`, `xl 12px`, `full
9999px`. Font: **Plus Jakarta Sans** everywhere (already bundled by round 1 — no font change
needed). Icons: Google **Material Symbols Outlined** — Flutter's `Icons.*` constants are the
same icon set by a different name; map by the glyph name in the HTML (`format_list_bulleted`,
`kitchen`, `menu_book`, `settings`, `tune`, `share`, `mic`, `delete`, `check`, `add`,
`remove`, `more_vert`) to the matching `Icons.*` constant, don't reinvent icon choices.

### 2.1 App bar — **RESOLVED in round 3, don't reopen**

Real markup:
```html
<header class="fixed top-0 w-full z-50 ... bg-surface-container-lowest/80 backdrop-blur-xl
  shadow-[0_1px_8px_rgba(30,41,59,0.04)]">
  <img alt="Sprout Shopping Logo" class="h-8 w-auto ..." src="<a real generated PNG logo>">
  <span class="... text-primary uppercase tracking-wider ...">Sprout Market</span>
  <h1 class="... text-on-surface font-semibold tracking-tight ...">My Lists</h1>
  <button aria-label="List options">⋮</button>
</header>
```

- **The logo is a real generated PNG image** (see the "Sprout Shopping Logo" screen,
  `projects/5506409629029201803/screens/c2599b67fa9f4514b959f2c433e3d9cb` — a 48px-tall
  sprout/leaf mark), not an icon-font glyph. Round 2 built a `Container` + `Icons.eco` badge
  instead (`shopping_list_page.dart`'s `_brandedTitle`). That was a reasonable placeholder
  when only a screenshot was available; now that the real asset exists, either export/bundle
  that PNG (ask the user first — it's Google-hosted generated art, not yet in this repo) or
  make an explicit, flagged decision to keep a code-drawn glyph instead.
- **The eyebrow text is `text-primary` (green), not muted/gray.** Round 2's `_brandedTitle`
  uses `context.fmColors.textMuted` for "FOOD MANAGER" — wrong color per Stitch.
- **The separator below the header is a shadow (`shadow-[0_1px_8px_rgba(30,41,59,.04)]`), not
  a border/divider.** Minor, but noted for fidelity.
- **There is no back arrow, and the title is the literal static string "My Lists" — not a
  specific list's name.** This is the important one: Stitch's "Shopping List" screen appears
  to model a *single unified grocery view* (all categories/items shown together under a
  generic "My Lists" heading), not this app's actual architecture of Lists Home → tap a
  specific list → a per-list `ShoppingListPage` with a back button and that list's own name
  in the title. Round 2 built the back-arrow + real-list-name version, on the (reasonable at
  the time, written into `tasks.md`'s T-SL-13 entry) assumption that "My Lists" was just
  Stitch's placeholder text for "insert the real title here." Having now seen the raw HTML,
  that assumption looks wrong: nothing else on the screen (bottom nav tab is also literally
  labeled "My Lists", not "Shopping List") suggests this was meant to be per-list at all.
  **This is a product/navigation-model question, not a restyle** — flag it back to the user
  before changing `ShoppingListPage`'s title/back-button behavior. Don't silently pick a side.

  **Resolved 2026-09-15**: checked in with the user, who chose the literal-match option —
  static "My Lists" title, no back arrow, with the "My Lists" bottom-nav tab (tapped again)
  or the Android back gesture returning to Lists Home instead. Implemented:
  `ShoppingListPage` is now `RootShellPage`'s tab-0 content (swapped in place of
  `ListsHomePage` once a list is opened) rather than a pushed route, so the bottom nav bar
  stays visible the whole time. `ShoppingListPage`/`ListsHomePage` both take optional
  `onDeleted`/`onOpenList` callbacks for this that fall back to the original push-based
  behavior when null. The real generated PNG logo is still not bundled (deferred, same
  reasoning as before — needs explicit user sign-off to add a Google-hosted asset to the
  repo); the code-drawn `Icons.eco` badge stays. See `tasks.md`'s "Round 3" section for the
  full commit description.

### 2.2 Filter chips — **RESOLVED in round 3**

`lib/design/core/chip.dart`'s unselected state now uses `FmShadow.card` instead of a border,
and fills with `colors.surfaceContainerLowest`. Verified live on the emulator (filter chips
row above the category list).

Matches round 2's structure reasonably well: pill buttons, `data-filter="all|produce|dairy|
pantry"`, selected = filled `bg-primary text-on-primary`. Difference: **unselected chips use
`shadow-sm`, not a border** (`bg-surface-container-lowest ... shadow-sm`, no border class at
all). Round 2's `FmCategoryFilterChips`/`FmChip` likely still draws a border on the
unselected state — check `lib/design/core/chip.dart` and switch to a shadow if it's currently
a border.

### 2.3 Category header — **RESOLVED in round 3**

`lib/design/list/category_header.dart`: title case restored, icon badge added
(`secondaryContainer` at 50% opacity, `w:h 24x24 radius 6`), count wired as a "N items" pill
(`surfaceContainer` bg, `onSurfaceVariant` text), green rule removed. `FmTypography
.categoryHeader`/`.categoryHeaderCount` retuned to match (18px/600/no letter-spacing; plain
body font, not mono). Verified live.

Real markup:
```html
<span class="w-6 h-6 rounded-md bg-secondary-fixed/50 flex items-center justify-center
  text-[13px]">🥬</span>
<h2 class="text-headline-sm text-on-surface">Fresh Produce &amp; Herbs</h2>
<span class="text-label-sm text-on-surface-variant bg-surface-container px-2 py-0.5
  rounded-full">4 items</span>
```

- **The emoji sits inside its own small rounded-square colored badge** (`w-6 h-6 rounded-md
  bg-secondary-fixed/50`), not bare next to the text.
- **The category name is title case** ("Fresh Produce & Herbs"), **not uppercase.** Round 2's
  `FmCategoryHeader` uppercases the label (`label.toUpperCase()` in
  `lib/design/list/category_header.dart`) — that's wrong per this screen.
- **The item count is a pill badge with the word "items"** (`bg-surface-container ...
  rounded-full`, text "4 items"), not a bare number in yellow/mono. Round 2 never wired a
  count onto `FmCategoryHeader` in `shopping_list_page.dart` at all (the `count` param exists
  on the widget per spec 008 but isn't passed) — Stitch expects one.
- **There is no green underline rule under the header.** Round 2 added one
  (`FmCategoryHeader`'s `border: Border(bottom: BorderSide(color: colors.green, ...))`) —
  not in Stitch; remove it.

### 2.4 Item row + checkbox — **RESOLVED in round 3**

`lib/design/list/list_row.dart`'s `_Checkbox` is now a filled `rounded-lg` square
(idle = `surfaceContainer`, checked = `secondaryContainer` fill + `onSecondaryContainer`
glyph — not `green`/white). Qty renders as a colored pill (`surfaceContainerLow`/`primary`
unchecked, `surfaceContainer`/`onSurfaceVariant` checked) instead of plain text. The T-SL-16
tray mechanism (`_categoryTrayTop`/`Side`/`Bottom`, `isLastInCategory`) was deleted entirely
from `shopping_list_page.dart` and replaced with plain gap spacing. All verified live.

**One deliberately NOT done**: Stitch's real item row also carries a separate `item-meta`
line below the qty pill (`"1 bunch • crisp dark leaves"` — quantity-unit + note joined with a
"•"), distinct from the qty pill itself. This app's current data model instead joins
quantity+unit into the single `qty` string shown IN the pill (e.g. `"2 L"`, via
`_qtyLabel()`), with `note` shown as its own separate line as before. Restyling the pill was
in scope for round 3; **reshaping which fields feed the pill vs. the meta line was not** —
flagged here, not silently changed, since it's a data-presentation decision (see
`_qtyLabel()`'s doc comment in `shopping_list_page.dart` if picking this up).

Real markup (unchecked):
```html
<article class="grocery-item flex items-center gap-3 p-3 bg-surface-container-lowest
  rounded-xl shadow-sm transition-all" data-checked="false">
  <button class="check-box w-6 h-6 rounded-lg bg-surface-container flex items-center
    justify-center text-transparent">
    <span class="material-symbols-outlined text-[18px]">check</span>
  </button>
  <span class="item-title text-label-lg text-on-surface truncate">Organic Tuscan Kale</span>
  <span class="px-1.5 py-0.2 rounded bg-surface-container-low text-primary text-label-sm">
    Qty 1</span>
  <p class="item-meta text-body-sm text-on-surface-variant truncate">1 bunch • crisp dark
    leaves</p>
</article>
```
Checked variant: `bg-surface-container-low/70 ... opacity-85` on the card,
`bg-secondary-container text-on-secondary-container` on the checkbox (filled, not the
`primary` green), name gets `line-through opacity-70`, qty badge becomes muted
(`bg-surface-container text-on-surface-variant`), meta line also gets `line-through opacity-60`.

Round 2 got the **individual floating card right** (rounded, `shadow-sm`, white fill — this
is exactly `FmListRow.cardStyle`'s intent in `lib/design/list/list_row.dart`, good). What's
wrong:

- **The checkbox is a rounded square (`rounded-lg`, 8px radius on a 24×24px box) with a
  *filled gray background when idle* (`bg-surface-container`), not a bordered/transparent
  box.** Round 2's `_Checkbox` in `list_row.dart` draws a transparent box with just a border
  outline when unchecked — wrong fill behavior per Stitch.
- **Checked state fills `secondary-container` (a mint/green-tinted pale fill,
  `#92f7c3`-family) with `on-secondary-container` glyph color, not the `primary` green.**
  Round 2 fills checked with `context.fmColors.green` directly — a more saturated, different
  green than Stitch's checked-state token.
- **Quantity is a colored pill badge next to the name** (`px-1.5 py-0.2 rounded
  bg-surface-container-low text-primary`, text "Qty 1"), not plain gray text after the name.
  Round 2's `_qtyLabel`/`FmListRow.qty` renders plain muted text (e.g. "1") with no badge
  styling at all — needs a pill treatment, and the label format is "Qty 1", not just "1".
- **There is no per-category "tray" bordered container.** This is the big one for T-SL-16:
  categories are separated purely by the outer `flex flex-col gap-5` spacing between
  `<section class="category-group">` blocks and `gap-2` inside each — **no shared border,
  no shared rounded box wrapping a header + its items.** Round 2's whole
  `_categoryTrayTop`/`_categoryTraySide`/`_categoryTrayBottom` mechanism in
  `shopping_list_page.dart` (added for T-SL-16) is based on a design element **that does not
  exist in the real Stitch screen.** Recommend removing it entirely and replacing with plain
  vertical `gap` spacing between category groups (a `SizedBox`/padding gap, no border, no
  radius, no `clipBehavior` tricks) — should also simplify the code back down since the whole
  per-row corner-position logic (`isLastInCategory`, `_categoryTrayInset`, etc.) goes away
  with it.

### 2.5 Add-item control — **RESOLVED in round 3**

`lib/design/lists/add_item_bar.dart` was rebuilt to match: a floating `rounded-2xl` dock
(`surfaceContainerLowest` @95%, `outlineVariant` border, `FmShadow.sheet`), positioned via a
`Positioned`/`Stack` wrapper in `shopping_list_page.dart` rather than sitting in the page's
own `Column` flow. Single input field, placeholder text, compact `− [n] +` stepper, rounded-
square (not circular) submit button. **Bug found and fixed during emulator verification**:
the stepper's `_miniStepButton` initially kept the OLD vertical up/down chevron glyphs
(`_ChevronCaretPainter`, left over from the pre-round-3 vertical layout) even though the
buttons were now laid out horizontally — visually wrong (chevrons instead of "−"/"+"). Fixed
by replacing it with a `_MinusPainter` (reusing the existing `_PlusPainter` for the increment
side). If you're touching this file again, double-check glyphs match the surrounding layout,
not just the old widget's leftover painter classes.

Real markup:
```html
<!-- Floating Add Item Dock -->
<div class="fixed bottom-16 left-0 right-0 z-40 px-margin-mobile pb-2 pointer-events-none">
  <div class="max-w-md mx-auto w-full bg-surface-container-lowest/95 backdrop-blur-md
    rounded-2xl p-2 shadow-xl pointer-events-auto border border-surface-container-high
    flex items-center gap-2">
    <div class="flex-1 flex items-center gap-2.5 px-3.5 h-11 bg-surface-container-low
      rounded-xl">
      <input placeholder="Add item name (e.g. Oat milk)..." ...>
    </div>
    <div class="flex items-center bg-surface-container-low rounded-xl p-1 gap-1 h-11">
      <button class="w-7 h-7 rounded-lg bg-surface-container-lowest shadow-sm">−</button>
      <span class="w-6 text-center font-semibold" id="qty-counter">1</span>
      <button class="w-7 h-7 rounded-lg bg-surface-container-lowest shadow-sm">+</button>
    </div>
    <button aria-label="Add item" class="w-11 h-11 rounded-xl bg-primary text-on-primary
      shadow-sm">+</button>
  </div>
</div>
```

This is **not** what round 2 built (T-SL-15). Real differences:

- **It's a floating "dock" that hovers *above* the bottom nav bar** (`fixed bottom-16`, i.e.
  offset up by the nav bar's own height), inside a single `rounded-2xl` (16px) card with
  `shadow-xl` and a visible `border` — not a bar pinned flush to the very bottom edge with a
  top-border divider (what `FmAddItemBar` currently does, per `DESIGN.md`'s "add bar
  separates by a border, not a shadow" note that round 2 kept for this element specifically —
  Stitch actually wants a shadow here too).
- **One field, no floating "Name" label at all** — just a plain input with a placeholder
  string ("Add item name (e.g. Oat milk)..."), `rounded-xl` (12px), no separate qty-field
  visual slot next to it with its own "Quantity" floating label.
- **The quantity stepper is a compact single-row `− [count] +` group**, not a text field with
  a floating "Quantity" label and a vertical mini-stepper column on its right edge. Both
  buttons are small (28×28px) rounded squares with their own `shadow-sm`, sitting on a shared
  `bg-surface-container-low rounded-xl` pill housing.
- **The submit "+" button is a rounded square (`rounded-xl`, 12px), not a circle.** Round 2
  (T-SL-15) explicitly made it a true circle (`FmRadius.pill`) reasoning "no label to clip" —
  that reasoning was sound given the assumption of matching a pill-shaped bar, but the actual
  target shape is a rounded square, not a pill/circle at all.

Recommend a near-total rebuild of `lib/design/lists/add_item_bar.dart` against this markup
rather than incremental tweaks — the layout model (floating dock, single field, inline compact
stepper) is different enough from what's there now that patching individual radii won't get
there.

### 2.6 Bottom nav — **RESOLVED in round 3**

`lib/pages/root_shell_page.dart`: labels corrected to "My Lists"/"Pantry & Fridge", selected-
tab indicator retinted to `secondaryContainer` at ~60% opacity (`0x9992F7C3`) behind the icon
only. Plus the tab-swap nav-model rework described in §2.1's resolution note. Verified live
(bottom nav stays visible while a list is open; tapping "My Lists" again returns to Lists
Home with the list's data intact).

Real: `format_list_bulleted` / "My Lists", `kitchen` / "Pantry & Fridge", `menu_book` /
"Recipes", `settings` / "Settings". Selected tab: `text-primary` + a pill background behind
just the icon (`bg-secondary-container/60`), not a filled pill behind icon+label together.

Round 2's `RootShellPage` (`lib/pages/root_shell_page.dart`) built: `Icons.list_alt` /
"List", `Icons.kitchen_outlined` / "Fridge", `Icons.menu_book_outlined` / "Recipes",
`Icons.settings_outlined` / "Settings" — icon choices are close enough (outlined variants of
the same concepts), but **labels should be "My Lists" and "Pantry & Fridge"**, not "List" and
"Fridge" — easy fix, and ties back into §2.1's open question about whether "My Lists" is
this app's real per-list screen title too.

## 3. List Options sheet vs `context-menu.html` — **RESOLVED 2026-09-15, round 4**

Round 3 fixed the light-theming gap (icon badges + rows now render correctly, verified live)
but implemented the icon badges with a **single uniform tint for every non-destructive row**
and, more importantly, **got the sheet's own surface type wrong**. Re-reading
`context-menu.html`'s literal markup (not just the screenshot) on 2026-09-15 found this; round
4 (same day) fixed it. **Implemented and verified live on `FoodManager_API35`**:
`lib/design/lists/list_options_sheet.dart` was rebuilt around a custom `Overlay`/
`OverlayEntry` popover (`_FmListOptionsPopover`/`_FmListOptionsCard`) anchored to the "⋮"
button's own `RenderBox` via a `GlobalKey` (`ShoppingListPage._listOptionsButtonKey`), with a
light dismiss-on-tap scrim and a 150ms fade+scale-from-95% entrance — replacing
`showFmBottomSheet` entirely for this one sheet. `FmListOptionRow` gained a `tint`
(`FmListOptionTint.primary/secondary/tertiary`, destructive rows always use the error tint)
and an optional `trailingIcon` field, wired per-row in `shopping_list_page.dart`'s
`_openListOptions()`/`_alexaOptionRow()` per §3.2's table below. `FmColorScheme` gained
`tertiary`/`onTertiary`/`tertiaryContainer`/`onTertiaryContainer` tokens (§3.2's hex values).
The header's item-count is now a `secondaryContainer`-family pill per §3.3. Screenshots
confirmed the popover renders top-right anchored with the light scrim, and that tap-outside
dismissal and the pop-then-act row-tap pattern (verified via a real "Manage Categories"
navigation) both still work correctly. The sections below are kept as the detailed spec this
was built against — useful if the popover ever needs to be revisited, not a to-do list anymore.

### 3.1 It's a top-anchored dropdown popover, NOT a bottom sheet — the big one

Real markup (`id="context-menu-wrapper"`, structure trimmed):
```html
<div class="relative w-full" id="context-menu-wrapper">
  <!-- dismiss-on-click-outside backdrop, NOT a bottom-sheet scrim -->
  <div class="fixed inset-0 top-16 bg-on-surface/10 backdrop-blur-[1px] z-40"
       onclick="this.parentElement.remove()"></div>
  <!-- the menu itself: a small anchored card, top-right, NOT full-width/bottom -->
  <div class="absolute right-3 top-1 z-50 w-72 bg-surface-container-lowest rounded-2xl
       shadow-2xl border border-surface-container-high overflow-hidden py-1.5
       animate-in fade-in zoom-in-95 duration-150">
    ...rows...
  </div>
</div>
```
This sits **inside the `<header>`**, positioned `absolute right-3 top-1` relative to it — i.e.
a `w-72` (288px-wide, NOT full-screen-width) rounded card anchored directly below/near the
"⋮" overflow button that opened it, with a light scrim behind it (`bg-on-surface/10`, barely
darkening — not a heavy modal barrier) and a fade+zoom-in entrance. **This is a classic
anchored dropdown/popover menu, not a `showModalBottomSheet`.** Confirmed visually too —
`context-menu.png` (the reference screenshot, same folder) shows a small rounded card
floating near the top-right of the screen, well short of full width, with the rest of the
shopping list still visible and only lightly dimmed behind it.

`FmListOptionsSheet` previously rendered via `showFmBottomSheet` (`bottom_sheet_shell.dart`) —
a full-width bottom-anchored modal that slides up from the screen's bottom edge, vs. Stitch's
top-right popover. **Fixed**: rebuilt as a custom `OverlayEntry` anchored to the "⋮" button's
`RenderBox` (via a `GlobalKey` on the `IconButton` in `shopping_list_page.dart`'s
`AppBar.actions`), sized to a fixed 288px width (matching `w-72`) and positioned top-right
below the app bar — the first of §3.1's two suggested approaches. The row content itself (icon
badge + title + description, badge, chevron) was reused close to as-is from the prior
`FmListOptionsSheet`/`_row` — this was a **container** rebuild, not a row-content rebuild.

### 3.2 Per-row icon tint and trailing glyph vary — fixed, was uniform

Real markup, one row per line (title → icon badge bg / icon color / material icon name →
trailing glyph):

| Row | Badge bg | Icon color | Icon | Trailing glyph |
|---|---|---|---|---|
| Manage Categories | `surface-container` | `primary` | `tune` | `chevron_right` |
| Share List | `surface-container` | `primary` | `share` | `chevron_right` |
| Connect Alexa | `secondary-fixed/40` | `secondary` | `graphic_eq` | `link` |
| Settings | `surface-container` | **`tertiary`** | `settings` | `chevron_right` |
| Delete List (destructive) | `error-container/50` | `error` | `delete_outline` | *(none)* |

Previously, `list_options_sheet.dart`'s `_row()` used a single `badgeIconColor`/`badgeBg`
computed from just `row.destructive` (primary-tinted for every non-destructive row,
error-tinted for the destructive one) — didn't vary per row. Fixed:
- **Connect Alexa's icon is now `graphic_eq`, not `mic_none`** (see
  `shopping_list_page.dart`'s `_alexaOptionRow()`, all four `FmListOptionRow` call sites) —
  Flutter's `Icons.graphic_eq`. Its trailing glyph is `link` (Flutter `Icons.link`), not the
  default chevron.
- **Added `tertiary`/`onTertiary`/`tertiaryContainer`/`onTertiaryContainer` to
  `FmColorScheme`** (`colors.dart`) using the real hex values from this file's own
  `<script id="tailwind-config">` dump (`"tertiary": "#4e5a51"`, `"tertiary-container":
  "#667269"`, `"on-tertiary": "#ffffff"`, `"on-tertiary-container": "#eaf7eb"`) — `tertiary`
  is used for the Settings row's icon color (its badge background stays `surfaceContainer`).
- The "VOICE" trailing badge (next to "Connect Alexa") now uses `secondaryContainer`/
  `onSecondaryContainer`, not `greenMuted`/`green`.
- `FmListOptionRow` gained a `tint` field (`FmListOptionTint` enum: `primary`/`secondary`/
  `tertiary` — destructive rows always resolve to the error tint regardless of `tint`) and an
  optional `trailingIcon` (defaults to `Icons.chevron_right`), both set per the table above at
  each call site in `shopping_list_page.dart`'s `_openListOptions()`/`_alexaOptionRow()`.

### 3.3 Header row: item count is a pill, not plain text — fixed

Real markup:
```html
<div class="px-3.5 py-2 border-b border-surface-container-low flex items-center justify-between">
  <span class="... uppercase tracking-wider font-semibold text-on-surface-variant">List Options</span>
  <span class="px-2 py-0.5 rounded-full bg-secondary-container/70 text-on-secondary-container
    font-label-sm text-[11px] font-semibold">11 items</span>
</div>
```
Previously rendered as plain `'$itemCount ${itemCount == 1 ? 'item' : 'items'}'` text
(`TextStyle(fontSize: 13, color: colors.textFaint)`). Fixed: now the same pill treatment as
the category header's count (§2.3) — `secondaryContainer` at ~70% opacity background,
`onSecondaryContainer` text, rounded-full. The "LIST OPTIONS" eyebrow's color was also fixed
to `onSurfaceVariant` (was `textMuted`, which doesn't exist in Stitch's palette for this role).

### 3.4 What's already right, keep as-is

Bottom divider before the destructive row, the destructive row's own red-tinted look, the
description line under each title, and the overall icon+title+description+trailing row
shape are all already correct — round 1/round 3 got these right. Don't rebuild what isn't
broken; this is about the popover container + per-row tinting above, layered onto the
existing row content.

## 4. Delete List confirmation vs `delete-confirm.html` — **RESOLVED in round 3**

Structurally already matched well (icon badge, title, subtitle, filled red confirm button,
neutral pill cancel, no checkbox) — round 1 built this correctly. The one real gap (the
dark-theming issue, same root cause as §3) is now fixed: `showFmDestructiveConfirmDialog`
wraps its content in `Theme(data: FmAppTheme.light(), child: ...)`
(`destructive_confirm_dialog.dart`), and the icon wash was migrated from an ad hoc
`colors.red.withValues(alpha: 0.12)` to the proper `colors.errorContainer` token. Verified
live on the emulator (screenshot matches `delete-confirm.html`'s structure — icon badge,
title, red filled confirm button, neutral cancel pill). Remember this screen uses its own
different, non-token raw-Tailwind palette (§1's caveat) if you're diffing hex values again —
that's expected, not a bug. **Re-verified twice on 2026-09-15**: first, `delete-confirm.html`
re-downloaded fresh via MCP and diffed byte-identical against the cached copy — no drift in
the source. Second (round 4, at the user's explicit request), re-triggered the real dialog
live on `FoodManager_API35` (List Options popover → Delete List → screenshotted → Keep List
(Cancel) to leave the list intact) — output still matches `delete-confirm.html` exactly,
confirming the round 4 List Options popover rebuild didn't regress this dialog.

## 5. Status board — check this first

Legend: ✅ done (verified live) · ⏳ in progress · ⬜ not started.

| # | Screen | Status | Notes |
|---|---|---|---|
| §2 | Shopping List - Sprout Market | ✅ | Round 3, 2026-09-15. See §2.1–2.6. |
| §3 | Shopping List - Context Menu Open (List Options popover) | ✅ | Round 4, 2026-09-15. See §3. |
| §4 | Delete List Confirmation - Sprout Market | ✅ | Round 1 + round 3 theming fix. Re-verified live on `FoodManager_API35` 2026-09-15 (round 4, at the user's request) — still matches `delete-confirm.html` exactly (icon badge, "Delete "X"?" title, exact subtitle copy, red "Yes, Delete List" button, neutral "Keep List (Cancel)" pill); no regressions from the round 4 List Options popover work. |
| §13/§14 | My Lists - All Lists Directory | ✅ | Round 13, 2026-09-15/16. Full rebuild of `ListsHomePage` against `my-lists.html` — see §14. List creation moved to a top "Start a Fresh List" card and Archive/Recipes content omitted, both per explicit user decisions. `flutter test` (full suite) + `flutter analyze` clean. **Live-verified on `FoodManager_API35`**: header, filter pills, quick-create flow, card rendering (progress bar, tags, empty state), tap-to-open, and tab-retap-to-return-home all confirmed working. |
| §15/§16 | Edit List Sheet - Sprout Market | ✅ | Round 14, 2026-09-16. Full rebuild against `edit-list-sheet.html` — see §16. Now the double-tap destination on My Lists (supersedes and deletes `ListActionsSheet`); added real `ShoppingList.icon`/`ShoppingList.color` persistence, closing §13/§14's flagged "no per-list icon variety" gap. `flutter test` (551 tests) + `flutter analyze` clean. **Live-verified on `FoodManager_API35`**, including catching and fixing a real save/reload race bug (icon/color silently discarded before the fix) — see §16. |
| §6 | Share List Sheet - Sprout Market | ✅ | Built round 5, dark-theme bug fixed round 6, live-verified round 13 (all 2026-09-15) — see §6. Confirmed on `FoodManager_API35` at both call sites (`ShoppingListPage` List Options → Share List, and `ListsHomePage`'s double-tap actions sheet → Share list): renders correctly in the app's light theme, recipient field + Generate button + Active Collaborators preview all work live. |
| §8 | Edit Item Drawer - Sprout Market | ✅ | Round 7/8, 2026-09-15. Rebuilt from scratch as `FmEditItemSheet` (`lib/design/lists/edit_item_sheet.dart`), wired via new `showFmEditItemSheet`; the old bespoke `lib/widgets/edit_item_sheet.dart` (dark, pre-Stitch, same class of gap the retired Share List Sheet had) is deleted. `flutter test` (564 tests) + `flutter analyze` clean; **live-verified on `FoodManager_API35`** (see §8.5) — category picker, custom-unit dialog, More Options/notes expand, Save Changes, and Delete Item all confirmed working end to end. |
| §9/§10 | Manage Categories - Sprout Market | ✅ | Round 9/10, 2026-09-15. Full rebuild against `manage-categories.html` — see §10. `flutter test` (585 tests) + `flutter analyze` clean. **Live-verified on `FoodManager_API35`** (real `adb` device, `emulator-5554`): sub-nav (list-name eyebrow, title, Done pill), info banner, add-category card (icon preview, text field, quick-suggestion chip, Add button + "X added" snackbar), aisle-sequence header + count pill, reorderable cards (icon badge cycling, item-count dot/muted styling), swipe-to-delete ("X moved to Uncategorized" snackbar), locked Uncategorized row (`FmRowLockedBadge`), double-tap-to-rename (light-themed `FmEditCategorySheet`, opens/dismisses correctly), and Done-pop-back (data intact) all confirmed working. Drag-reorder and the Reset button's precise timing were not separately hand-verified over raw `adb input` (unreliable for a long-press gesture) but are covered by dedicated, passing widget tests that exercise the identical gesture-arena code. |
| §11/§12 | Customize Category Sheet - Sprout Market | ✅ | Round 11/12, 2026-09-15. Full build against `customize-category.html` — see §12. Added real `Category.icon`/`Category.color` persistence (a genuine data-model change, not just a restyle) plus `CategoryRepository.update`; superseded the rename-only `FmEditCategorySheet` (deleted). `flutter test` (568 tests) + `flutter analyze` clean. **Live-verified on `FoodManager_API35`**: sheet opens on double-tap, swatch/icon selection works, Save Category persists and propagates to both the Manage Categories row and the Shopping List's filter chips. Cancel/Delete Category covered by passing widget tests, not independently re-driven live this round (see §12 for why). |
| §17/§18 | Settings - Sprout Market | ✅ | Round 15, 2026-09-16. Full rebuild against `settings.html` — see §18. `flutter test` (full suite, 510 tests) + `flutter analyze` clean. Deleted the entire unused, never-wired pre-Stitch `lib/design/settings/` component library (spec 008 scaffolding for a screen shape Stitch superseded) and the superseded `join_household_sheet.dart` (inline invite-code redemption replaces it). Fixed a real bug found along the way: `_confirm()`/`_changeVoiceList()`'s dialogs used the page's own (unthemed) `context` instead of the local `Theme(data: FmAppTheme.light())` wrapper, silently falling back to `FmColorScheme.dark()` — same class of bug `destructive_confirm_dialog.dart` already fixed once; applied the same wrap-in-`Theme` fix. **Live-verified on `FoodManager_API35`**: header, Account card (Sign in with Google button, unauthenticated state), Shared Lists card's inline invite-code redemption (typed a code, tapped Join, got the real "We couldn't find that code" error inline), Alexa card (Connect to Alexa button), Pantry & List Behavior's auto-delete segmented pills and item-density picker (tapped both, persisted and relabeled correctly), Data & Privacy toggle, and About card's Open Source Licenses row (opens Flutter's real `showLicensePage`, listing actual pubspec dependencies) all confirmed working. |
| — | Coming Soon - Pantry & Recipes | ⬜ | Not yet compared. App already has `fridge_page.dart`/`recipes_page.dart` placeholders. |
| — | Sprout Shopping Logo (brand asset) | ⬜ | A real generated PNG/SVG mark exists in Stitch but is not bundled in the repo (flagged, not resolved, in §2.1) — needs explicit user sign-off before adding a Google-hosted asset to the repo. Revisit if/when the user wants the branded app-bar logo instead of the code-drawn `Icons.eco` badge. |
| — | "Sprout Market Shopping & Grocery App" | ⬜ | Scope unclear — inspect before treating as a real screen to build against; may be an overview/prompt artifact rather than a UI screen. |
| §19 | Regression audit, round 19 | ✅ | 2026-09-17. User reported inconsistencies on "most pages" despite every screen showing ✅ above. Re-verified live on `FoodManager_API35` and found the status board's per-screen claims were still individually accurate, but found **two real, high-impact regressions in shared chrome that every "done" screen sits inside** — see §19. Both fixed, live-verified, `flutter test` (510 tests) + `flutter analyze` clean. |
| §20 | Shopping List - Swipe to Delete & Undo Toast | ✅ | Round 20, 2026-09-18. Downloaded fresh via MCP (`projects/5506409629029201803/screens/1087dfc3f8964a08bd0404f981a2d1e1`, cached at `.gstack/browse-reports/stitch-check/html/swipe-undo.html`) — a screen not previously in this doc's catalog. See §20. `flutter test` (511 tests) + `flutter analyze` clean. **Live-verified on `FoodManager_API35`**: swipe-left delete reveal (red `#BA1A1A` fill, "DELETED" label, white/20%-fill circular delete-icon badge, right-aligned, clipped to the row's own rounded corners) and the dark floating undo toast (icon badge, bold item name, `primary-fixed` UNDO pill, depleting `secondary-fixed` progress bar) both confirmed matching the real markup pixel-for-pixel. The swipe-right check-off reveal (no Stitch source for this direction — that screen only demonstrates delete) was mirrored using the same shape/icon-badge/label pattern in the app's existing green swipe-direction color, per the widget's own doc comment; not independently live-verified this round (same builder as the live-verified delete path, only color/icon/label differ). |

**Share List Sheet - Sprout Market is built, its dark-theme bug is fixed, and it's now
live-verified (round 13, 2026-09-15)** — see §6 for the full ground-truth diff and the live
verification trace.

**Edit Item Drawer - Sprout Market is built, tested, and live-verified (round 8, 2026-09-15)** —
see §8 for the full ground-truth diff and what changed.

**Manage Categories - Sprout Market is built, tested, and live-verified (round 9/10,
2026-09-15)** — see §10 for the full ground-truth diff and what changed.

**Customize Category Sheet - Sprout Market is built, tested, and live-verified (round 11/12,
2026-09-15)** — see §12 for the full ground-truth diff and what changed.

**My Lists - All Lists Directory is built, tested, and live-verified (round 13, 2026-09-15/16)** —
see §14 for the full ground-truth diff, the two user-decided deviations, and the live verification
trace.

**Edit List Sheet - Sprout Market is built, tested, and live-verified (round 14, 2026-09-16)** —
see §16 for the full ground-truth diff, the double-tap-destination handoff from the now-deleted
`ListActionsSheet`, and a real save/reload race bug caught and fixed live.

**Settings - Sprout Market is built, tested, and live-verified (round 15, 2026-09-16)** — see §18
for the full ground-truth diff, the deleted pre-Stitch `lib/design/settings/` component library,
and the real dialog-theming bug caught and fixed along the way.

Every screen in scope is now ✅ except the two ⬜ rows below (Coming Soon placeholder and the
ambiguous "Sprout Market Shopping & Grocery App" screen) and the flagged, not-yet-decided brand
logo asset. Per §0's process contract: for every other not-yet-started row, ask the user which to pick up,
update it to ⏳ before starting, and set up MCP access for it (re-verify connection per §1,
download its HTML into `.gstack/browse-reports/stitch-check/html/`) the same way this and prior
sessions did.

## 6. Share List Sheet vs `share-list.html` — built round 5, live-verified round 13, 2026-09-15

### Ground truth

`.gstack/browse-reports/stitch-check/html/share-list.html`/`share-list-wrapped.txt`
(`id="share-list-modal"`, ~line 399 of the wrapped copy), same Material-3-ish token system as
`shopping-list.html`/`context-menu.html` (confirmed via this screen's own
`<script id="tailwind-config">` dump — see §1's caveat that not every Stitch screen shares one
system; this one does). Real markup, structure trimmed:

```html
<div class="fixed inset-0 z-50 flex flex-col justify-end ..." id="share-list-modal">
  <div class="... bg-on-surface/40 backdrop-blur-sm ..." onclick="...remove()"></div>
  <div class="relative w-full max-w-md mx-auto bg-surface-container-lowest rounded-t-3xl
       shadow-2xl border-t border-surface-container-high ... animate-in slide-in-from-bottom">
    <!-- drag handle -->
    <div class="... w-10 h-1.2 rounded-full bg-outline-variant/60 ..."></div>
    <!-- header: icon badge + title + subtitle (list name) + close X -->
    <div class="... border-b border-surface-container-high/60">
      <div class="w-9 h-9 rounded-xl bg-secondary-container ..."><span>share</span></div>
      <h2>Share Shopping List</h2>
      <p>Weekly Essentials &amp; Groceries</p>
      <button aria-label="Close modal">close</button>
    </div>
    <!-- body -->
    <label>person_add · Share with / Recipient Name · Step 1 of 2</label>
    <div class="... bg-surface-container-low rounded-xl border ... focus-within:border-primary">
      <input placeholder="e.g., Alex &amp; Jamie">
    </div>
    <button class="... bg-primary text-on-primary ...">key · Generate Invite Code</button>
    <div class="bg-surface-container-low/70 border border-secondary-container/50 rounded-2xl ...">
      <span>verified · INVITE CODE GENERATED</span>
      <span class="bg-secondary-container ...">timer · Active 48h</span>
      <div class="... bg-surface-container-lowest rounded-xl border ...">
        <span>6-Digit Join Code</span>
        <span class="text-headline-lg ... text-primary select-all">849 203</span>
        <button class="bg-primary-fixed ...">content_copy · Copy</button>
      </div>
      <span>Can also enter code manually in Settings → Join</span>
      <button>refresh · Regenerate</button>
    </div>
    <span>share · Send via Quick Share</span>
    <div class="grid grid-cols-3 gap-2">
      <button><div class="bg-secondary-fixed/50 text-secondary">sms</div>Text / SMS</button>
      <button><div class="bg-secondary-container text-on-secondary-container">chat</div>WhatsApp</button>
      <button><div class="bg-surface-container text-primary">link</div>Copy Code / Link</button>
    </div>
    <div class="pt-2 border-t border-surface-container-high/60">
      <span>ACTIVE COLLABORATORS (2)</span><span class="text-primary">Syncing live</span>
      <!-- one row per collaborator: avatar initial, name, subtitle, access pill -->
      <div>S · Sarah Jenkins · Owner (You) · <span class="bg-surface-container">Full access</span></div>
      <div>A · Alex River · Joined via invite · <span class="bg-secondary-container/60">Can edit</span></div>
    </div>
  </div>
</div>
```

Full Tailwind token dump (`share-list-wrapped.txt` line 7-14) matched
`shopping-list.html`'s exactly, plus the `*-fixed` family this screen is the first to actually
use: `primary-fixed #abf4ae`, `on-primary-fixed #002107`, `primary-fixed-dim #90d794`,
`secondary-fixed #92f7c3`, `on-secondary-fixed #002113`, `secondary #006c48`,
`surface-container-high #dee8ff` — none of these existed on `FmColorScheme` before this round
(only `tertiary`/`tertiaryContainer` had been added, in round 4 for §3). Added all seven this
round (`lib/design/tokens/colors.dart`), light values source-verified from this screen's own
tailwind-config dump, dark values left as unmaintained unstyled passthroughs (same "dark mode is
dropped" convention as every other Stitch-round addition — see `tertiary`'s round-4 precedent).

### Per-element diff against the retired `lib/pages/share_list_sheet.dart`

The retired widget was a **completely different design language**: hardcoded dark hex
(`0xFF1E2329` surface, `0xFF1FD07A` accent green, `0xFFFCD535` yellow reveal color), a circular
icon-only Generate button, a bordered "share code" box with a Done-link header — none of it
traced to Stitch at all (its own doc comment said as much: "Visual spec: share-list-sheet design
(native-app pixel spec)" — a different, pre-Stitch source). Every visual element below is
therefore new, not a tweak:

- **Bottom sheet shell**: `rounded-t-3xl` (24px, not the app's usual 16px `FmRadius.sheet`),
  `surfaceContainerLowest` fill, `surfaceContainerHigh` border, centered thin drag-handle bar —
  a bespoke shell (not `FmBottomSheet`/`showFmBottomSheet`), same reasoning the retired widget's
  own doc comment already gave for this specific sheet (header needs icon badge + title +
  subtitle + close X, not the shared shell's fixed Done-only slot).
- **Header**: icon badge (36×36, `rounded-xl`, `secondaryContainer`/`onSecondaryContainer`,
  `share` icon) + title "Share Shopping List" + subtitle = the real list name (new — the
  retired widget had no per-list context, just a generic "Share list" title) + circular close
  "X" (new — the retired widget used a text "Done" link instead).
- **Recipient field**: label row with `person_add` icon + "Step 1 of 2" — new visual furniture,
  same underlying required-name behavior as before. Placeholder copy ported from Stitch
  ("e.g., Alex & Jamie").
- **Generate button**: full-width `rounded-xl` with icon+label ("Generate Invite Code") —
  replaces the retired widget's small circular icon-only button.
- **Code result card**: `secondaryContainer`-bordered `rounded-2xl` card, "INVITE CODE
  GENERATED" eyebrow, a **real** "Active Xh"/"Active Xm" pill computed from
  `InviteResult.expiresAt` (not Stitch's hardcoded "48h" — this app's invites are 1 hour, per
  the retired widget's own preserved doc comment), a large tracked code display labeled "Join
  Code" (not "6-Digit" — the real code is 5 characters, confirmed against
  `test/design/lists/share_list_sheet_test.dart`'s and the retired page test's fixtures), and a
  `primaryFixed`-chip "Copy" button (new token, added this round).
- **Regenerate**: `InviteService` has no separate regenerate endpoint (only
  `generateInvite`/`redeemInvite`) — implemented as re-invoking the exact same `generateInvite`
  call for a fresh code/expiry, per this round's product decision (flagged in the widget's file
  header too).
- **Caption**: "Can also enter code manually in Settings → Join via code" — verified against
  `settings_page.dart`'s real "SHARING" section (`_SelectableRow(label: 'Join via code', ...)`,
  line ~291) rather than copied verbatim from Stitch's own "Settings → Join" (this app's real
  row label is "Join via code", not bare "Join").
- **Quick Share row**: three equal-width `rounded-xl` cards — Text/SMS (`secondary`-tinted),
  WhatsApp (`secondaryContainer`-tinted), and **"Copy Code"** (not "Copy Code / Link" — this app
  has never had a shareable URL, Clarifications Q3, a deliberately preserved decision). The
  third button's icon was also swapped from Stitch's literal `link` glyph to a copy-icon glyph
  (`content_copy`) since a link icon would misleadingly imply a URL exists — flagged as a
  deliberate icon substitution, not an oversight.
- **Active Collaborators preview — genuinely new** (Stitch has this, the retired widget didn't
  at all): a read-only preview fed by real `MembershipInfo` → `FmCollaboratorPerson` data via
  the same `MembershipService.getMembers` pattern `ShoppingListPage._openCollaborators`/
  `ListsHomePage._openCollaborators` already use (including their offline-graceful-cache
  behavior — this widget adds nothing on top beyond a defensive catch-and-retry around the
  caller's loader, so a caller-side failure shows a muted "Retry" row rather than an unhandled
  exception or a stuck spinner). **Not a replacement** for `FmCollaboratorsSheet` ("Shared
  with", full remove/leave management) — that sheet and its `_openCollaborators()` entry points
  are untouched. Stitch's per-person "Full access"/"Can edit" pills are **fictional for this
  app** — `MembershipInfo` carries only `isOwner`, no access tier — replaced with an honest
  "Owner"/"Member" pill, and subtitle "Owner (You)"/"Owner"/"Joined via invite" derived from
  `isOwner` + whether the row is the viewer's own device.

### What changed (files)

- `lib/design/tokens/colors.dart`: added `secondary`, `primaryFixed`, `onPrimaryFixed`,
  `primaryFixedDim`, `secondaryFixed`, `onSecondaryFixed`, `surfaceContainerHigh` to
  `FmColorScheme` (light values source-verified per above; dark unmaintained passthroughs).
- `lib/design/lists/share_list_sheet.dart`: `FmShareListSheet` rebuilt from scratch against the
  real markup — new required `listName`/`generateInvite` (now returns a local
  `FmShareInviteResult { code, expiresAt }` value type, not the service-layer `InviteResult`,
  keeping this design-system file decoupled from `services/`)/`loadCollaborators`/
  `viewerDeviceId` params, optional `onShareText`/`onShareWhatsApp`/`onCopyCode`. New
  `showFmShareListSheet(...)` convenience opener (bespoke shell, see above) replaces the old
  `showFmBottomSheet`-based composition.
- `lib/design/lists/share_list_sheet.widgetbook.dart`: rebuilt use-cases for the new API
  (generate/reveal, generate-failure, and a new collaborators-load-failure case).
- `lib/pages/shopping_list_page.dart`: List Options "Share List" row now calls a new
  `_openShareList()` (wraps `showFmShareListSheet`, maps `InviteResult` → `FmShareInviteResult`,
  wires `share_plus`/`Clipboard` for the quick-share callbacks) and a new
  `_loadShareCollaborators()` (re-reads the list from `ListRepository` rather than trusting
  `_listHouseholdId`, so the preview is correct even on the very first share before this page's
  own household state has caught up — falls back to a single locally-known "You" row when no
  household exists yet at all).
- `lib/pages/list_actions_sheet.dart` / `lib/pages/lists_home_page.dart`: the **other** live
  call site for the old sheet (Lists Home's double-tap actions sheet, `ListActionsSheet`/
  `showListActionsSheet` — a separate, still-dark, pre-Stitch surface not itself in scope for
  this round) also pointed at the retired widget; rewired to the new `showFmShareListSheet` too
  (new required `viewerDeviceId`/`loadCollaborators` params on `showListActionsSheet`, a new
  `ListsHomePage._loadCollaboratorsPreview` mirroring the shopping-list-page version) so the app
  still compiles and works with only one real share-sheet implementation left. This was
  necessary wiring, not a restyle of that other (out-of-scope) dark sheet itself.
- **Deleted** `lib/pages/share_list_sheet.dart` (the retired widget, `ShareSheetColors`/
  `ShareSheetType` included) and `test/pages/share_list_sheet_test.dart` — nothing references
  the old widget any more.
- `test/design/lists/share_list_sheet_test.dart`: rewritten for the new API/keys (header,
  generate/reveal/retry/regenerate, quick-share callbacks, collaborators preview
  loaded/failed/retry).
- `test/pages/list_actions_sheet_test.dart` /
  `test/pages/list_actions_sheet_offline_other_actions_test.dart`: updated for
  `showListActionsSheet`'s two new required params and the new sheet's field/button keys.

### Live verification — DONE on `FoodManager_API35` (round 13, 2026-09-15)

`flutter test` (572 tests, at the time round 5 was built) and `flutter analyze` passed clean back
in round 5, but per §0.4/CLAUDE.md's Definition of Done point 3 that round's environment had no
`adb`/emulator access, so this row stayed unresolved. Round 13 re-verified fresh MCP access (this
screen's HTML re-downloaded and `diff`'d byte-identical against the cache — no drift) then drove
the real app on `FoodManager_API35` (`adb.exe` at
`C:\Users\atSim\AppData\Local\Android\Sdk\platform-tools`, emulator already running). Confirmed,
screenshotted, against the real "Aldi" list at **both** call sites:

- `ShoppingListPage` → List Options popover → "Share List": the sheet renders correctly in the
  app's **light** theme (not dark — confirming round 6's `Theme(data: FmAppTheme.light())` fix
  actually holds live, not just in the source), matching `share-list.html`'s layout — icon badge +
  "Share Shopping List" + "Aldi" subtitle + close X, recipient field with "Step 1 of 2", green
  "Generate Invite Code" button. Typing a recipient name ("TestFriend") enables the Generate
  button (was disabled/muted before). The Active Collaborators preview loads real data
  (`MembershipService`) and shows "1 · Owner (You)", confirming that section's real-I/O path
  works, not just its static layout.
- `ListsHomePage` → double-tap the Aldi row → `ListActionsSheet` (still dark/pre-Stitch, correctly
  out of scope per this section's own file-list note) → "Share list": opens the same
  correctly-light-themed `FmShareListSheet`, confirming the second call site's `showListActionsSheet`
  rewiring (also from round 6) works live too.

"Generate Invite Code" itself was not driven to completion this round (needs `FoodManager.Api`
running locally, and the specific network round-trip isn't what round 6's fix was about — the fix
was the dark-theme regression, now conclusively confirmed resolved on both call sites). §6's
status-board row is flipped to ✅ on the strength of this verification.

## 8. Edit Item Drawer vs `edit-item-drawer.html` — built + live-verified 2026-09-15, round 7/8

### Ground truth

`.gstack/browse-reports/stitch-check/html/edit-item-drawer.html`/`-wrapped.txt`
(`id="edit-item-modal"`, ~line 264 of the wrapped copy). Re-downloaded fresh via
`mcp__stitch__get_screen` at the start of this round and `diff`'d byte-identical against the
cached copy — no drift. Same Material-3-ish shared token system as `shopping-list.html`/
`share-list.html` (confirmed via this screen's own `<script id="tailwind-config">` dump — one new
token this screen needed that no prior round had added: `primary-container` (`#3a7d44`), the
Save Changes button's fill — added to `FmColorScheme` this round). Real markup, structure
trimmed:

```html
<div class="fixed inset-0 z-50 flex flex-col justify-end ..." id="edit-item-modal">
  <div class="fixed inset-0 bg-on-background/40 backdrop-blur-[2px] ..."></div>
  <div class="relative z-10 w-full max-w-md mx-auto bg-surface-container-lowest
       rounded-t-[28px] shadow-2xl border-t border-surface-container-high flex flex-col
       max-h-[90vh] overflow-hidden">
    <!-- drag handle -->
    <!-- header: title "Edit Item" + subtitle "Weekly Essentials • Fresh Produce" + close X
         (no icon badge, unlike Share List Sheet's header) -->
    <div class="px-margin-mobile py-4 overflow-y-auto flex flex-col gap-4 flex-1 pb-6">
      <!-- Item Name: label + framed field with an inline clear "x" button -->
      <!-- Category: label + button (icon badge + name + expand_more chevron) -->
      <!-- Quantity & Unit: label, then [stepper group] + [scrollable unit pill row] -->
      <!-- More Options: bordered rounded-2xl card, tune icon + label + chevron,
           expands to Notes/Brand Preferences (textarea + "26/100" counter) and a
           "Mark as staple item" heart-icon toggle row -->
    </div>
    <!-- footer: "Save Changes" (bg-primary-container) + "Delete Item" (text-error) -->
  </div>
</div>
```

### Per-element diff against the previously-live `lib/widgets/edit_item_sheet.dart`

The app's actual wired widget was **not** the design-system's own `FmEditItemSheet`
(`lib/design/lists/edit_item_sheet.dart`, a spec-008 port of the pre-Stitch prototype that had
zero call sites outside its own widgetbook use-cases) — it was a separate, bespoke
`lib/widgets/edit_item_sheet.dart` (`EditItemSheet`/`showEditItemSheet`), hardcoded dark
(`AppColors.surfaceCard`/`AppColors.primary` etc.), never Stitch-traced at all. Exactly the same
"two implementations, the live one is the untraced dark one" pattern the retired Share List Sheet
had (§6) — flagged as an open question in §7's setup note, now resolved the same way §6 resolved
it: the design-system component was rebuilt to match Stitch and is now the one, single wired
implementation; the old bespoke widget is deleted.

- **Shell**: `rounded-t-[28px]` (28px, between the app's usual 16px `FmRadius.sheet` and Share
  List Sheet's 24px), `surfaceContainerLowest` fill, `surfaceContainerHigh` border, `max-h-90vh` —
  a bespoke shell (`showFmEditItemSheet`, not `showFmBottomSheet`), same reasoning
  `showFmShareListSheet` already gives for its own sheet (this drawer needs its own
  title+subtitle+close header and two-button footer, not the shared shell's fixed Done-only
  slot).
- **Header**: title "Edit Item" + subtitle `"{listName} • {categoryName}"` (live — updates as the
  category selector changes) + circular close "X". No icon badge here (unlike Share List Sheet's
  header, which does have one) — confirmed from the real markup, not assumed.
- **Name field**: framed `rounded-xl` field with a small circular clear "x" button inside it — new
  versus the old widget's plain bordered field with no clear affordance.
- **Category selector — genuinely new UI, not in the old widget's visual language at all** (the
  old widget had a `PopupMenuButton`-based dropdown with no Stitch counterpart to trace): an icon
  badge (`categoryIconFor`, reused from `FmCategoryHeader`'s convention) + category name + chevron
  button styled to match Stitch. **Stitch's own screen never shows the picker's open state** — the
  actual selection UI (`_CategoryPickerSheet`, a simple checked-list bottom sheet) is this round's
  own reasonable extension of the design system's existing list-sheet conventions, not a pixel
  trace, and is flagged as such in the file's doc comment.
- **Quantity & Unit — restructured**: a compact `−/count/+` stepper group (36×36px buttons,
  matching the floating add-item dock's stepper treatment from §2.5) alongside a horizontally
  scrollable unit-pill row. Two real product decisions, both flagged in the file header rather
  than silently made:
  - Quantity is **stepper-only, no direct numeric text entry** — Stitch's own markup is a `<span>`
    for the count, not an `<input>`, and the previously-live widget already had this exact
    behavior (int, floored at 1 — spec 015 US3, pre-landing review). Not a regression, a straight
    port of both sources agreeing.
  - Stitch's own unit-pill vocabulary ("bunch", "pcs", "bag", "box", "lb") is specific to its own
    mock item (kale) — kept this app's existing item-agnostic default chips
    (`fmEditItemSheetUnitChips`: L / kg / mL / g, spec 008) restyled to Stitch's pill treatment,
    plus a new "Custom…" chip (Stitch's own "custom..." chip, given real behavior via a small
    dialog since the static mock never defines what it does) so free-text units aren't lost.
- **More Options**: now a bordered `rounded-2xl` card (was a bare label row before) with the same
  tune-icon-and-chevron toggle, expanding to a Notes/Brand Preferences field with a live
  `"{length}/100"` character counter (was uncapped free text before, no counter).
- **"Mark as staple item" toggle — deliberately NOT built**, flagged rather than silently dropped:
  `ShoppingItem` has no `isStaple` (or equivalent) field anywhere in the data model. Adding one
  would mean a real schema/persistence change across `ShoppingListRepository`/`json_store.dart` —
  well outside a visual restyle and a YAGNI violation (constitution) absent a product ask. Omitted
  entirely rather than shipped as a checkbox with nowhere to persist to.
- **Footer — genuinely new**: "Save Changes" (`primaryContainer` fill, the new token this round
  added) replaces the old widget's small top-right "Done" text link; "Delete Item" (error-tinted,
  `delete_outline` icon) is new entirely — the old widget had no delete affordance at all
  (`ShoppingListPage` only had swipe-to-delete, `Dismissible`/`_deleteItem`, with its own 4s undo
  toast). Wired to a new required `onDelete` callback that invokes that exact same
  `_deleteItem`/undo flow — an additional entry point to existing behavior, not a new deletion
  behavior of its own.

### What changed (files)

- `lib/design/tokens/colors.dart`: added `primaryContainer` (`#3A7D44` light / unmaintained dark
  passthrough) — the Save Changes button's fill, source-verified via this screen's own
  `tailwind-config` dump.
- `lib/design/lists/edit_item_sheet.dart`: `FmEditItemSheet` rebuilt from scratch against the real
  markup. New API: `listName`/`categoryId`/`categories` (a new `FmEditItemCategoryOption` DTO —
  `id`/`name`/`icon` — keeping this design-system file decoupled from `models/category.dart`, same
  convention as `FmCollaboratorPerson`) and `onDelete` are now required alongside the existing
  `name`/`onDone`/`quantity`/`unit`/`note`; `FmEditItemSheetResult` gained `categoryId`. New
  `showFmEditItemSheet(...)` opener (bespoke shell + `FmAppTheme.light()` wrap, same gap-avoidance
  pattern `showFmShareListSheet`/`showFmDestructiveConfirmDialog`/`showFmListOptionsSheet` already
  established). New private `_CategoryPickerSheet`.
- `lib/design/lists/edit_item_sheet.widgetbook.dart`: rebuilt use-cases for the new API (default
  pre-filled state, a seeded custom unit, no quantity/unit seeded, long-name/note overflow check).
- `lib/pages/shopping_list_page.dart`: `_handleNameDoubleTap` now calls `showFmEditItemSheet`
  (mapping `_categories` to `FmEditItemCategoryOption` via `categoryIconFor`) instead of the old
  `showEditItemSheet`; `onDelete` wired to the existing `_deleteItem`. Import of
  `../widgets/edit_item_sheet.dart` removed.
- **Deleted** `lib/widgets/edit_item_sheet.dart` (the old bespoke widget) and
  `test/edit_item_sheet_test.dart` — nothing references the old widget any more; the now-empty
  `lib/widgets/` directory... actually still holds `rename_category_sheet.dart`, so it stays.
- `test/design/lists/edit_item_sheet_test.dart`: rewritten for the new API/keys (anatomy, quantity
  stepper, category selector + picker, unit chips + custom-unit dialog, More Options/notes,
  Save Changes commit, Delete Item, dismiss-without-committing, realistic-width regression).
- `test/pages/shopping_list_page_recategorise_via_edit_sheet_test.dart`: updated to the new
  `fm-edit-item-category-button`/`fm-edit-item-category-option-<id>`/`fm-edit-item-save` keys.

One real bug caught by the regression test during this round (not just asserted away): the
"Notes / Brand Preferences" label + character-counter `Row` overflowed horizontally at 360dp with
a long note — reproduced directly (not just inferred from the test failure), root-caused to the
label `Text` having no `Expanded`/`Flexible`, and fixed by wrapping it in `Flexible` with
`overflow: TextOverflow.ellipsis`. The regression test initially hung/timed out under
`pumpAndSettle` while this bug was live (an unresolved layout error during `AnimatedSize`'s
interpolation appears to prevent the animation from ever settling) rather than failing fast —
worth knowing if a future overflow bug in this file produces a timeout instead of a clean
assertion failure.

### §8.5 Live verification — DONE on `FoodManager_API35`

Unlike round 5/6 (no `adb` on `PATH` in that session), this session found `adb.exe` at
`C:\Users\atSim\AppData\Local\Android\Sdk\platform-tools\adb.exe` (not on `PATH` by default — add
it to `PATH` or invoke by full path) with `FoodManager_API35` already running
(`emulator-5554`). Ran `./deploy/deploy-flutter.ps1`, then drove the real app via `adb shell input
tap`/`uiautomator dump` (to get exact element bounds rather than guessing screen coordinates from
a screenshot) and `adb shell screencap`. Confirmed, screenshotted, against the real "Aldi" list's
seeded items:

- The drawer opens on double-tapping an item's name (a real double-tap needs ~150ms between taps
  at the adb level — much faster taps register as two independent single-taps and just toggle
  strike-through instead, which is exactly what the app's own `_doubleTapWindow` (260ms) should do
  and did).
- Header shows "Edit Item" / "Aldi • Dairy" (list name • live category), matches Stitch's layout.
- Category selector opens `_CategoryPickerSheet` listing every category with the current one
  checked (✓ next to "Dairy").
- The "custom…" unit chip opens the dialog, accepts text, Cancel dismisses without changing
  anything.
- "More Options" expands to reveal the Notes field with a live "0/100" counter.
- "Save Changes" closes the sheet and returns to the list with changes applied (verified via a
  no-op edit: category picker opened then dismissed with the back button, Save Changes tapped,
  item unchanged as expected).
- "Delete Item" (tried on "Cheese") closes the sheet, removes the item from its category
  immediately (Dairy's count dropped from 3 to 2), and triggers the existing undo-toast flow —
  confirming `onDelete` really does invoke the pre-existing `_deleteItem` path end to end, not a
  parallel one.

No screenshot-vs-`edit-item-drawer.png` pixel diff was done (out of scope for this round — the
structural/token fidelity was verified via the ground-truth diff above, and this pass confirms the
*implementation* renders and behaves correctly live, which is what CLAUDE.md's Definition of Done
actually requires). §8's status-board row is flipped to ✅ on the strength of this verification.

## 12. Customize Category Sheet vs `customize-category.html` — built + live-verified 2026-09-15, round 11/12

### Ground truth

`.gstack/browse-reports/stitch-check/html/customize-category.html`/`-wrapped.txt`
(`data-purpose="category-customization-sheet"`,
`projects/5506409629029201803/screens/51e3b17aa09f4abe9ea3a0ada75ae1ec`). Re-downloaded fresh via
`mcp__stitch__get_screen` at the start of this round and `diff`'d byte-identical against the
cached copy — no drift. **This screen uses its own raw Tailwind palette** (`sprout-*`, `gray-*`,
`emerald-*`, `rose-*`, ...), not the Material-3-ish shared token system `shopping-list.html`/
`share-list.html`/`edit-item-drawer.html`/`manage-categories.html` all share — same caveat §1
already flagged for `delete-confirm.html`. Real markup, structure trimmed:

```html
<section aria-label="Customize Category Sheet" class="... bg-white rounded-t-4xl shadow-sheet ...">
  <!-- drag handle -->
  <div class="... flex items-center justify-between border-b ...">
    <h2>Customize Category</h2>
    <button aria-label="Close sheet" id="btn-close-modal">×</button>
  </div>
  <div class="flex-1 overflow-y-auto ...">
    <div data-purpose="category-name-section">
      <label>Category Name</label>
      <input id="category-name-input" value="Pantry &amp; Essentials">
      <!-- pencil icon, decorative -->
    </div>
    <div data-purpose="color-picker-section">
      <h3>Background Color</h3>
      <!-- 20 swatches, grid-rows-2 grid-flow-col, horizontally scrollable -->
    </div>
    <div data-purpose="icon-picker-section">
      <h3>Icon</h3>
      <input type="search" placeholder="Search 100+ icons (e.g. fruit, bakery, dairy, meat...)">
      <!-- 10 filter chips: All / Produce & Fruit / Bakery & Grains / Meat & Seafood / Dairy /
           Pantry & Spices / Beverages / Household / Frozen / Snacks -->
      <!-- 6-col icon grid, max-h-52 overflow-y-auto -->
    </div>
  </div>
  <footer data-purpose="sheet-actions">
    <button>Cancel</button>
    <button>Save Category</button>
    <button>Delete Category</button> <!-- "(Editing existing item)" per its own comment -->
  </footer>
</section>
```

Radius: `rounded-t-4xl` (36px — this screen's own `borderRadius.4xl: 2.25rem`), the largest of any
sheet built so far (Share List 24px, Edit Item Drawer 28px). No icon badge in the header (title +
close X only, same as Edit Item Drawer's header shape).

### Real, concrete data-model change — not a display-only restyle

`Category` (`models/category.dart`) had no persisted `icon`/`color` field before this round — the
handover had flagged this exact gap since §2.3's `categoryIconFor` doc comment and §9/§10's
decorative-badge-cycling workaround. Since this screen exists specifically to let a user choose
and remember a per-category icon/color, building it as a picker with nowhere to save would leave
it permanently half-finished (CLAUDE.md's "no half-finished implementations" rule) — added both
fields (nullable, additive, no migration needed for existing saved categories) and
`CategoryRepository.update(id, {name, icon, color})` (replacing the narrower `rename`, its only
call site). Every place that previously called `categoryIconFor(category.name)` with a real
`Category` object in scope now prefers `category.icon ?? categoryIconFor(category.name)`
(`shopping_list_page.dart`'s category header + edit-item-sheet category mapping,
`category_filter_chips.dart`, `category_management_page.dart`'s `_CategoryCard`), so a customized
category's emoji shows up everywhere, not just on this one screen. `category_management_page.dart`'s
`_badgeColorForCategory` also now prefers the persisted swatch background over the old
row-position decorative cycle when `category.color` is set.

Two decisions flagged rather than silently invented, since Stitch's own static mock doesn't wire
either behavior:
- **The 20 color swatches are their own dedicated palette**
  (`lib/design/tokens/category_swatches.dart`), not folded into `FmColorScheme` — this screen's
  own non-M3 palette (see above), and these are user-choosable *content*, not reusable UI-role
  tokens (same category as `category_management_page.dart`'s `_quickSuggestions` const list).
  Values are Tailwind v3's well-known defaults for stock class names (e.g. `emerald-100`); five
  swatches (Sage Green, Warm Terracotta, Coral Blossom, Warm Olive, Chocolate Clay) gave a literal
  arbitrary hex directly in the markup — copied verbatim.
- **Icon search + category filter chips are real, working filters — not inert.** Stitch's own JS
  (`live-preview-interactions`) only wires swatch/icon *selection*, never actual filtering, and the
  search placeholder's "100+ icons" is aspirational copy — the real markup lists exactly 30 emoji,
  grouped by HTML comments (Pantry Essentials/Bakery & Grains/Proteins & Seafood/Drinks &
  Beverages/Cleaning & Pet) that don't line up 1:1 with the 9 visible filter-chip labels either.
  Implemented real search+chip filtering against a new, own-invention group assignment per icon
  (`_iconCatalog` in `customize_category_sheet.dart`) rather than shipping a non-functional search
  bar, since Stitch's own mock is silent on what either should do.

### What changed (files)

- `lib/models/category.dart`: added nullable `icon`/`color` fields + `fromJson`/`toJson` support.
- `lib/services/category_repository.dart`: `rename(id, name)` replaced with a general
  `update(id, {name, icon, color})` (each param independently optional).
- `lib/design/tokens/category_swatches.dart` (new): the 20-swatch palette
  (`FmCategorySwatch { id, label, background, checkColor }`), `fmCategorySwatchById`/
  `fmDefaultCategorySwatch`.
- `lib/design/lists/customize_category_sheet.dart` (new): `FmCustomizeCategorySheet` +
  `showFmCustomizeCategorySheet` — bespoke `rounded-t-[36px]` shell (title-only header, no icon
  badge, matching Edit Item Drawer/Share List Sheet's precedent for a sheet whose header/footer
  shape doesn't fit `FmBottomSheet`'s fixed Done-only slot), name field, swatch grid, icon
  search+chips+grid, Cancel/Save Category/Delete Category footer.
- `lib/design/lists/customize_category_sheet.widgetbook.dart` (new): two use-cases (no prior
  icon/color; already-customized).
- **Deleted** `lib/design/lists/edit_category_sheet.dart` (`FmEditCategorySheet`, rename-only) and
  its widgetbook/test files — its one call site (`CategoryManagementPage`'s double-tap) now opens
  the Customize Category Sheet instead, which supersedes it (name editing plus icon/color plus
  delete, in one sheet). `lib/widgetbook_main.dart` updated to register the new use-cases in its
  place.
- `lib/pages/category_management_page.dart`: `_rename`/`_handleNameDoubleTap` replaced with
  `_customize`/`_handleNameDoubleTap` opening the new sheet; `_CategoryCard`'s icon badge prefers
  `category.icon`/persisted swatch color over the decorative fallback when set; header doc comment
  updated to reflect both.
- `lib/pages/shopping_list_page.dart`, `lib/design/lists/category_filter_chips.dart`,
  `lib/design/list/category_header.dart`: icon-fallback wiring + doc comment updates described
  above.
- `test/category_repository_test.dart`: `rename` test renamed to `update`, plus a new test for
  independent icon/color persistence.
- `test/design/lists/customize_category_sheet_test.dart` (new): header/close, name field validity,
  swatch selection + default, icon search/chip filtering + selection, Cancel/Save/Delete footer
  actions (10 tests).
- `test/pages/category_management_page_customize_test.dart` (new, replaces
  `category_management_page_rename_test.dart`): double-tap opens the sheet, Save Category commits
  name+icon+color through real `CategoryRepository` I/O.

One real rendering gotcha hit while writing the widget tests (not a production bug, but worth
recording): `GridView.builder`/`ListView.builder`'s lazy item-building did **not** eagerly build
items beyond roughly the initial viewport even with an explicit large `cacheExtent` set — reliably
reproduced in isolation with a minimal `GridView.builder` outside this file entirely, so it's a
property of this Flutter version's lazy-list building under `pumpAndSettle`, not something this
widget's code caused. Fixed by having the tests actually scroll (`tester.dragUntilVisible` +
`ensureVisible`) before tapping an off-screen swatch/chip/icon, same as a real user would have to —
more correct test behavior anyway, not a workaround.

### Live verification — DONE on `FoodManager_API35`

`adb.exe` on `PATH` (`C:\Users\atSim\AppData\Local\Android\Sdk\platform-tools`),
`FoodManager_API35` already running (`emulator-5554`). Ran `./deploy/deploy-flutter.ps1`, then
drove the real app via `adb shell input tap` + `screencap`, screenshotting throughout. Confirmed
against the real "Aldi" list's "Produce" category: double-tapping the row opens the sheet
matching `customize-category.html`'s layout (title + close X, name field with pencil, 2-row
scrollable swatch grid with the current selection ring+check, search bar, 10 filter chips, 6-col
icon grid); tapping a different swatch (pink) and a different icon (🥕) updates the live selection
state correctly; **Save Category** closes the sheet and the Manage Categories row immediately
shows the new pink badge + carrot icon; navigating back to the Shopping List screen confirms the
change persisted and propagated to `FmCategoryFilterChips` ("🥕 Produce (0)"), not just the one
screen it was set from. Cancel/Delete Category were not independently re-driven live over raw
`adb input` this round (a second double-tap attempt hit emulator input flakiness unrelated to the
app — an Android system text-toolbar overlay from a stray tap, not a Food Manager bug) but are
both covered by passing widget tests that exercise the identical code paths
(`customize_category_sheet_test.dart`'s "Cancel closes without saving"/"Delete Category ..." cases).
§11/§12's status-board row is flipped to ✅ on the strength of this combined live+automated
verification, per CLAUDE.md's Definition of Done — same standard round 9/10 already used for its
own not-independently-live-re-verified drag/reset actions.

## 14. My Lists vs `my-lists.html` — built + live-verified 2026-09-16, round 13

### Ground truth

`.gstack/browse-reports/stitch-check/html/my-lists.html`/`-wrapped.txt`
(`projects/5506409629029201803/screens/eaac8d08f8934973a924d2ce04a8b7ad`, "My Lists - All Lists
Directory"). Downloaded fresh this round (first analysis — see §13's setup note). Same
Material-3-ish shared token system as `shopping-list.html`/`share-list.html`/etc. Real markup,
structure trimmed:

```html
<header>...same branded-title pattern as §2.1 ("FOOD MANAGER"/"My Lists"), plus a
  context-menu button and a circular avatar...</header>
<main>
  <!-- Filter Pills: All Lists (4) / Personal / Shared (group icon) / Archived -->
  <!-- Welcome / Quick Create Action Card: icon badge, "Start a Fresh List" heading,
       "Blank list, smart pantry restock, or recipe meal plan" subtitle, then a
       framed inline form (edit_note icon + name input + "Create" pill button) -->
  <!-- Grocery Lists Container: one card per list — icon badge (varies per card:
       local_mall/restaurant/yard/shelves), name, "Updated X ago"/"Created yesterday" +
       "• {author}" subtitle, a progress row ("N of M items collected" + "NN%") over a
       colored bar, then a tags/footer row (item-count pill, a context tag like
       "Recipe Linked"/"Shared", "View items"/"Re-open list" + chevron) -->
  <!-- Quick Inspiration / Recipe Sync Banner: "Browse Saved Recipes" -->
  <!-- Bottom Sheet Menu Modal: Share/Rename/Duplicate/Delete -->
</main>
```

This screen carries substantially more fictional demo data than any prior round — per-card
percentage-complete, an "Archived" filter + "Re-open list" state, "Recipe Linked" tags, and a
recipe-browsing banner, none of which trace to anything in this app's real data model.

### Two decisions checked with the user before building (2026-09-15/16)

- **List creation relocated to a top "Start a Fresh List" card**, replacing the previous bottom
  add-bar entirely — the user's explicit choice, matching Stitch exactly over the lower-risk
  alternative (restyle the bottom bar in place).
- **Archive + Recipes content omitted outright** — the user's explicit choice, over building a
  real archive feature to back it. No `ShoppingList.archived` field was added; the "Archived"
  filter pill, "Re-open list", "Recipe Linked" tags, and the "Browse Saved Recipes" banner are
  all simply not present. "All Lists"/"Personal"/"Shared" filter pills are real (from
  `householdId`); per-list progress bars are real (from actual item/purchased counts).

### Further deviations, each flagged rather than silently invented (see
`lib/pages/lists_home_page.dart`'s own file-header doc comment for the full list)

- Every card uses the same icon/badge (no per-list icon variety) — Stitch's own per-card icons
  trace to fictional per-list "type" data this app's `ShoppingList` model has no field for.
- No "who last updated it" attribution (Stitch's "• Sarah" tag) — `ShoppingList` has no per-edit
  attribution, only `updatedAt`; the subtitle shows a real relative-time label instead.
- The existing owner/shared collaborator badges (tappable, `FmCollaboratorsSheet`) and the
  drag-handle reorder (FR-015) are both kept even though Stitch's own screen shows neither — real
  functionality this redesign isn't dropping just because the mock is silent about it (same
  precedent Manage Categories' reorder capability already established, §9/§10).
- **Reordering only applies to the unfiltered "All Lists" view** — dragging within a
  Personal/Shared subset has no well-defined meaning against the single underlying
  `displayOrder` without inventing a whole per-filter ordering concept; own decision, not traced
  to Stitch (which shows no drag affordance at all).
- The double-tap "List Actions" sheet was flagged in round 13 as staying the existing, richer
  `ListActionsSheet`, out of scope for this round — that boundary lasted exactly one round:
  round 14 (STITCH-HANDOVER.md §15/§16) rebuilt that exact destination as `FmEditListSheet`
  against Stitch's own "Edit List Sheet" screen, retiring `ListActionsSheet` entirely.

### What changed (files)

- `lib/pages/lists_home_page.dart`: rebuilt from scratch against the real markup (see diff
  above) — `_header`/`_filterChips`/`_quickCreateCard`/`_listCard` replace the old
  `_topBar`/`_body`/`_listRow`/`_addBar`; `_ListsFilter` enum + `_filteredLists` getter added.
  `_handleReorder` gained the classic raw-`onReorder` off-by-one correction (switching from
  `ReorderableListView.builder`'s already-adjusted `onReorderItem` to
  `SliverReorderableList`'s raw `onReorder`, needed so the create-card/filter-pills can sit above
  the list in one `CustomScrollView`). All existing state/service-calling methods (`_load`,
  `_commitAdd`, `_open`, `_openActions`, the Alexa flow methods, `_deleteList`/`_undoDelete`,
  `_openCollaborators`, etc.) are untouched — this was a visual-layer rebuild, not a logic
  rewrite.
- `test/pages/lists_home_page_reorder_test.dart`: drag distance increased (`-200` → `-400`) —
  the new cards are taller (icon badge, progress bar, footer tags) than the old flat rows, so the
  drag needs to travel further to cross into the row above.

One real bug caught during this round's own build/test pass (not just asserted away):
`SliverReorderableList` throws "No Material widget found" the moment a drag actually starts,
since it re-parents the dragged item into an `Overlay` outside this page's own `Material`
ancestor — fixed by wrapping each card's `InkWell` in an explicit `Material(color:
Colors.transparent, ...)`.

### Live verification — DONE on `FoodManager_API35`

`adb.exe` on `PATH`, `FoodManager_API35` already running. Ran `./deploy/deploy-flutter.ps1`, then
drove the real app via `adb shell input tap` + `screencap`. Confirmed: header/eyebrow/avatar
render correctly; tapping "Shared" filters to just the shared "Aldi" card and back; typing a name
into the top card and tapping Create adds a new "Costco" list with "Updated just now" and updates
both "All Lists"/"Personal" counts; tapping a card opens `ShoppingListPage` normally (nav-model
swap intact, bottom nav stays visible); re-tapping the "My Lists" bottom-nav tab while a list is
open returns to Lists Home with all state intact (both cards present, correct progress/empty
states). Double-tap-to-open-actions-sheet was not independently re-driven live this round (adb's
double-tap timing is unreliable, same recurring caveat earlier rounds hit) but is covered by 5
passing widget test files exercising that exact gesture against real service state. §13/§14's
status-board row is flipped to ✅ on the strength of this combined live+automated verification.

## 16. Edit List Sheet vs `edit-list-sheet.html` — built + live-verified 2026-09-16, round 14

### Ground truth

`.gstack/browse-reports/stitch-check/html/edit-list-sheet.html`/`-wrapped.txt`
(`projects/5506409629029201803/screens/5205327a343943c2a9318c91f4d41268`, "Edit List Details -
Sprout Market"). This screen's own raw Tailwind palette (`sprout-*`/`mint-*`) is again distinct
from the shared M3 system (§1's caveat), and its blurred background (a "My Lists" mock behind the
sheet) uses yet another palette variant — irrelevant, only the foreground
`data-purpose="edit-list-bottom-sheet"` sheet itself was built against. Real markup, structure
trimmed:

```html
<div data-purpose="edit-list-bottom-sheet" class="... rounded-t-[32px] ...">
  <!-- drag handle -->
  <!-- header: live icon-preview badge + "Edit List Details" + list-name subtitle + close X -->
  <div class="... space-y-5">
    <!-- 1. List Name field (input + inline clear "x") -->
    <!-- 2. Icon & Color Customizer: 7 horizontal icon buttons, 6 color-swatch circles -->
    <!-- 3. Quick List Actions: Duplicate List / Share & Invite, 2-col grid -->
    <!-- 4. Alexa Integration Card: icon + "Sync with Amazon Alexa" + "Default Voice" badge +
         "Alexa, add oat milk to {listName}" + toggle switch + "Voice updates synced" +
         "Settings" link -->
    <!-- 5. Delete List section: ALWAYS-VISIBLE inline warning card (icon + "Delete '{name}'?" +
         "This will remove all N items and unshare it from {person}. This action cannot be
         undone." + Cancel/Delete Forever buttons) -->
    <!-- Save List Changes button -->
  </div>
</div>
```

### The double-tap destination changes hands (again)

Round 13 (§13/§14, same day) flagged the double-tap "List Actions" sheet as staying the existing
`ListActionsSheet`, deliberately out of scope. This round is exactly that scope arriving: Stitch's
"Edit List Sheet" **is** the redesigned double-tap destination, and it's a strict superset of what
`ListActionsSheet` did (name + new icon/color customization + duplicate + share + Alexa + delete,
all in one place) — so per the same precedent every prior superseding round established (Customize
Category Sheet over `FmEditCategorySheet`, Edit Item Drawer over the old bespoke widget, Share List
Sheet over the old bespoke widget), the old sheet is retired rather than kept alongside a second,
competing destination. `lib/pages/list_actions_sheet.dart` (`ListActionsSheet`/
`showListActionsSheet`) and its zero-real-call-site design-system twin
`lib/design/lists/list_actions_sheet.dart` (`FmListActionsSheet`, a spec-008 port that was never
actually wired to any page — same "orphaned duplicate" pattern `FmEditCategorySheet` and the old
`lib/widgets/edit_item_sheet.dart` both were) are both deleted, along with their tests/widgetbook.
`lib/pages/duplicate_list_sheet.dart` (the mode-picker `ListActionsSheet.duplicate` used) stays —
still dark/pre-Stitch, out of scope, same boundary `FmCollaboratorsSheet`'s shared shell already
drew for itself in an earlier round — `ListsHomePageState._handleDuplicate` now calls it directly.

### Real, concrete data-model change (not a display-only restyle)

Same reasoning §11/§12 (Customize Category Sheet) already gave for `Category`: this screen exists
to let a user choose and persist a per-list icon/color, so `ShoppingList.icon`/`ShoppingList.color`
(`models/shopping_list.dart`) and `ListRepository.updateAppearance` were added this round — building
the picker with nowhere to save would leave it permanently half-finished. My Lists' own card badge
(§13/§14) had already flagged "no per-list icon variety" as a real, known gap; this sheet is what
closes it. `lib/design/tokens/list_swatches.dart` holds the 6-swatch palette (own dedicated content
list, not `FmColorScheme` tokens — same reasoning `category_swatches.dart` already gives) and the
7-icon catalog, both copied verbatim from the real markup (`edit-list-sheet-wrapped.txt` lines
222-262) — no search/filter needed at this size, unlike the Customize Category Sheet's 30-icon
grid.

### Decisions flagged rather than silently invented

- **The delete zone is collapsed behind a "Delete List" link by default**, expanding to Stitch's
  inline warning+confirm UI only on tap — Stitch's own static markup renders it permanently open,
  which would mean a destructive section is always on screen even when nobody asked for it.
- **Copy changed**: Stitch's "This action cannot be undone" is false for this app — deleting a
  list already offers a real ~4s undo toast (`ListsHomePageState._deleteList`) — so the inline
  warning says so instead of the (inaccurate) irreversibility claim.
- **The Alexa toggle is a real state-machine mapping, not a fictional on/off**: this app's Alexa
  connection is per-Google-account with at most one *designated* voice list at a time (spec 012's
  four-state matrix — `DrawerAlexaState`), not an independent per-list capability Stitch's toggle
  implies. `FmEditListAlexaState` (this file's own presentation-only mirror of `DrawerAlexaState`,
  decoupled from `services/`) drives the toggle: **notConnected** → off, any tap starts the real
  connect flow; **thisList** → on, turning off calls the real `stopUsingThisListForAlexa`;
  **otherList**/**noListChosen** → off, an owner turning on calls the real
  `useThisListForAlexa` (re-point, not a fresh link — matches the retired sheet's own
  "no re-link on re-point" behavior, still covered by
  `lists_home_page_alexa_source_of_truth_test.dart`). Non-owners see the toggle disabled except in
  the `notConnected` case (any member can start a first connection), matching the retired sheet's
  owner-gating rule exactly.
- **Owner-gating**: Share & Invite and the Delete zone are owner-only (hidden/absent for a
  non-owner) — the name field and icon/color customizer are not gated, matching the retired
  sheet's own rule that renaming has no owner check.

### What changed (files)

- `lib/models/shopping_list.dart`: added nullable `icon`/`color` fields + `fromJson`/`toJson`.
- `lib/services/list_repository.dart`: added `updateAppearance(listId, {icon, color})` — separate
  from `rename` (no validation, no sync-broadcast side effect, purely local/decorative).
- `lib/design/tokens/list_swatches.dart` (new): `FmListSwatch`, `fmListSwatches` (6),
  `fmListIconChoices` (7).
- `lib/design/lists/edit_list_sheet.dart` (new): `FmEditListSheet` + `showFmEditListSheet` —
  bespoke `rounded-t-[32px]` shell (same "own header/footer shape doesn't fit `FmBottomSheet`"
  reasoning every other bespoke sheet this spec built already gives), `FmEditListAlexaState`,
  `FmEditListResult`.
- `lib/design/lists/edit_list_sheet.widgetbook.dart` (new): three use-cases (not connected;
  owner + thisList; non-owner + otherList).
- **Deleted**: `lib/pages/list_actions_sheet.dart`, `lib/design/lists/list_actions_sheet.dart`,
  `lib/design/lists/list_actions_sheet.widgetbook.dart`, and their tests
  (`test/design/lists/list_actions_sheet_test.dart`,
  `test/pages/list_actions_sheet_test.dart`,
  `test/pages/list_actions_sheet_offline_other_actions_test.dart`).
- `lib/pages/lists_home_page.dart`: `_openActions` now opens `showFmEditListSheet`; new
  `_mapAlexaState`, `_handleDuplicate`, `_openShareList` helpers; `_listCard`'s icon badge prefers
  `list.icon`/the persisted swatch color over the decorative default when set (closing §13/§14's
  flagged gap).
- `test/design/lists/edit_list_sheet_test.dart` (new): header/close, name field validity, icon +
  swatch selection, quick actions (incl. owner-gating), the full Alexa-toggle state matrix
  (4 states × owner/non-owner), delete-zone collapse/expand/cancel/confirm, Save (21 tests).
- `test/list_repository_test.dart`: new `updateAppearance` test.
- `test/pages/lists_home_page_actions_sheet_instant_test.dart`,
  `..._actions_sheet_offline_caption_test.dart`, `..._alexa_option_test.dart`,
  `..._alexa_source_of_truth_test.dart`, `..._voice_link_action_menu_offline_test.dart`: rewritten
  against the new sheet's keys (`fm-edit-list-*`) instead of the retired sheet's literal button
  text — same interactions/assertions, new surface.

One real bug caught live (not by the test suite — see below): `_openActions` fired `rename` and
`updateAppearance` as two independent `unawaited` calls, then immediately `await _load()`.
`_load()`'s `getAllOrdered()` could — and reproducibly did, live on-device — race ahead of the
still-in-flight disk writes and overwrite the in-memory `_lists` with stale (pre-save) objects,
silently discarding the just-saved icon/color (name survived only because the test list's name
didn't happen to change). `JsonStore.update` itself serializes correctly (a `_writeChain`), so the
two writes never corrupted each other on disk — the bug was purely that `_load()` didn't wait for
either to finish. Fixed by chaining `rename().then((_) => updateAppearance(...))` into a captured
`pendingSave` future and awaiting it before `_load()`. The widget-test suite (mocked repositories)
never exercised real `JsonStore` I/O timing closely enough to catch this — worth remembering next
time a save-then-reload sequence is built against the real file-backed repositories.

### Live verification — DONE on `FoodManager_API35`

`adb.exe` on `PATH`, `FoodManager_API35` already running. Ran `./deploy/deploy-flutter.ps1`, drove
the app via `adb shell input tap` + `screencap`. adb's double-tap timing was unusually stubborn
this round (many single-tap-only opens before one finally landed as a real double-tap — same
recurring caveat every round's double-tap verification hits) but eventually succeeded: confirmed
the sheet renders exactly per the ground truth above (icon-preview badge, name field, 7-icon/
6-swatch picker, Duplicate List/Share & Invite buttons, Alexa card with the toggle correctly off
for a not-yet-connected personal list, collapsed "Delete List" link, Save button); selecting the
🍏 icon and the blue swatch updated the live header-badge preview immediately; **Save List
Changes** closed the sheet and the "Costco" card's badge updated to the picked icon/color on Lists
Home. Reopening the sheet initially showed the *default* state instead of the just-saved one —
that's the race bug above, caught by this exact live check, not the test suite; after the fix,
redeployed and reopening now correctly shows the picked apple/blue every time, including surviving
a full app relaunch (confirmed real disk persistence, not just in-memory state). §15/§16's
status-board row is flipped to ✅ on the strength of this verification.

## 10. Manage Categories vs `manage-categories.html` — built + live-verified 2026-09-15, round 9/10

### Ground truth

`.gstack/browse-reports/stitch-check/html/manage-categories.html`/`-wrapped.txt`
(`projects/5506409629029201803/screens/4e4c2bf61e5344fdbab697bb548d61fb`). Re-downloaded fresh via
`mcp__stitch__get_screen` at the start of this round and `diff`'d byte-identical against the cached
copy — no drift. Same Material-3-ish shared token system as `shopping-list.html`/`share-list.html`/
`edit-item-drawer.html` (confirmed via this screen's own `<script id="tailwind-config">` dump), plus
two tokens no prior round had needed: `tertiary-fixed` (`#d9e6da`) and `surface-container-highest`
(`#d8e3fb`) — added to `FmColorScheme` this round (`tertiaryFixed`/`onTertiaryFixed`/
`surfaceContainerHighest`, light values source-verified from this dump; dark left as unmaintained
passthroughs, same convention as every prior round's additions). Real markup, structure trimmed:

```html
<div class="flex items-center justify-between py-space-sm mb-space-sm"><!-- sub-nav -->
  <a class="... text-tertiary ..." href="#">
    <span class="material-symbols-outlined">arrow_back</span>
    <span class="... text-tertiary uppercase ...">Weekly Essentials</span>
    <span class="font-headline-sm ... font-semibold">Manage Categories</span>
  </a>
  <button class="h-9 px-4 rounded-full bg-primary text-on-primary ...">Done</button>
</div>
<div class="bg-surface-container-low rounded-xl p-space-md ..."><!-- info banner -->
  <div class="w-8 h-8 rounded-full bg-primary-fixed ..."><span class="material-symbols-outlined">route</span></div>
  <p class="font-semibold">Organize In-Store Flow</p>
  <p class="text-on-surface-variant">Drag handles to align categories with your local market
    aisles, or insert custom sections tailored to this list.</p>
</div>
<div class="bg-surface-container-lowest rounded-xl p-space-md shadow-sm ..."><!-- add-category card -->
  <label class="... text-tertiary uppercase ...">Create Custom Category</label>
  <div class="flex items-center gap-2 bg-surface-container-low p-1.5 rounded-xl">
    <button id="emojiSelectorBtn" class="...">🥬</button>
    <input id="categoryNameInput" placeholder="Category name (e.g., Bakery, Deli)...">
    <button id="addCategoryBtn" class="bg-primary text-on-primary ...">+ Add</button>
  </div>
  <span class="text-tertiary">Quick suggestions:</span>
  <!-- 5 pill chips: 🥖 Bakery / 🧃 Beverages / ❄️ Frozen Foods / 🥨 Snacks / 🧴 Care (data-name="Personal Care") -->
</div>
<div class="flex items-center justify-between mb-2 px-1"><!-- aisle-sequence header -->
  <span class="text-tertiary uppercase">Aisle Sequence</span>
  <span class="w-5 h-5 rounded-full bg-surface-container-highest ...">5</span>
  <span class="text-tertiary"><span class="material-symbols-outlined">open_with</span> Hold &amp; drag</span>
</div>
<!-- Reorderable rows: icon badge (rotating bg per row: primary-fixed / surface-container-high /
     secondary-fixed / surface-container / tertiary-fixed) + name (title case) + item-count line
     (dot + "N items in list", or muted "0 items in list" + opacity-90 on the whole row when 0) +
     trailing drag_indicator button -->
<div class="mt-space-lg bg-surface-container-lowest rounded-xl p-space-md shadow-sm"><!-- tip footer -->
  <div class="w-7 h-7 rounded-lg bg-secondary-fixed ..."><span class="material-symbols-outlined">tips_and_updates</span></div>
  <p class="font-semibold">How aisle sequencing works</p>
  <p class="text-on-surface-variant">The category order configured above dictates your walking
    route in the supermarket. Checked categories automatically bundle your grocery rows under
    clear navigational sections on the main list.</p>
  <button id="resetLayoutBtn" class="text-secondary ...">Reset to Default Market Layout</button>
  <span class="text-tertiary">Auto-saved</span>
</div>
```

### Per-element diff against the previously-live `category_management_page.dart`

The previously-live page was **entirely pre-Stitch**: a standard dark `AppBar` titled "Manage
Categories" with an automatic back button, a "DOUBLE-TAP TO EDIT" hint banner, plain `FmListRow`
rows (uppercased names, no icon, no item count, flat left-accent-stripe/bottom-divider look — see
`list_row.dart`'s now-corrected header comment), and a floating-bottom `_addBar()` with no icon
preview or quick suggestions. Every visual element below is a rebuild, not a tweak — same "two
implementations, the live one was untraced" pattern §6/§8 already hit, except here there was only
ever the one (dark) implementation to begin with, not a competing design-system component.

- **Screen shell**: no more standard `AppBar` — this screen's own sub-nav bar (back +
  `{list.name}` eyebrow (uppercased) + "Manage Categories" title + a `primary`-filled "Done" pill,
  both tap targets popping the route) replaces it, matching §2.1's app-bar-eyebrow convention and
  §3/§6/§8's precedent of a screen/sheet owning its own header when Stitch's shape doesn't fit a
  generic slot. Renders via a local `Theme(data: FmAppTheme.light())` wrap (this page is
  `Navigator.push`ed from `ShoppingListPage`, mounting above that page's own light wrap on the
  shared root `Navigator` — same gap `showFmShareListSheet`/`showFmDestructiveConfirmDialog`/
  `showFmListOptionsSheet` already had to fix for their own surfaces).
- **Info banner + tip footer — genuinely new**, no counterpart in the old page at all: a
  `route`-icon banner explaining drag-to-reorder, and a closing `tips_and_updates`-icon card
  explaining aisle sequencing plus the reset action (see below) and an "Auto-saved" label (no
  explicit save button anywhere in this feature — matches the app's existing autosave-on-mutation
  behavior, just newly surfaced as copy).
- **Add-category card — real UI rebuild**: emoji preview + name field + icon-and-label "Add"
  button on one input row, plus a horizontally-scrollable quick-suggestions chip strip. The old
  page's add bar was a bare text field + circular plus button with no preview/suggestions at all.
  Two decisions flagged rather than silently invented (`Category` has no persisted icon field, see
  `category_header.dart`'s `categoryIconFor` doc comment):
  - The icon preview is **not** independently tappable to cycle an arbitrary emoji set the way
    Stitch's own JS mock does (`emojiSelectorBtn`) — there's nowhere to persist a manually chosen
    icon, so the preview instead live-derives from [categoryIconFor] as the name field changes.
  - Quick-suggestion chips fill the name field (and, indirectly, the preview) rather than
    committing immediately — matches Stitch's own JS (`input.value = name; ...; input.focus()`,
    no auto-submit).
- **Aisle-sequence header — new**: eyebrow + a `surfaceContainerHighest` count-pill (total
  category count, not item count) + a "Hold & drag" hint. The old page had no such header at all.
- **Reorderable rows — full rebuild** (`_CategoryCard`, a new private widget — `FmListRow`'s
  checkbox-centric contract doesn't fit Stitch's icon-badge/item-count/drag-grip shape, so this
  screen no longer composes it at all, unlike every other page in this design system):
  - **Icon badge**: a 40×40 `rounded-xl` square, background cycling through five tokens by row
    position (`primaryFixed`/`surfaceContainerHigh`/`secondaryFixed`/`surfaceContainer`/
    `tertiaryFixed`) — matches Stitch's own static per-row styling (rows 1-5 in the mock each use
    a different one of exactly these five). Purely decorative/recomputed every build, same
    reasoning as the icon-preview decision above — not persisted per category.
  - **Name**: title case (`category.name` as-is), **not uppercased** — the old page's
    `FmListRow(titleStyle: category)` uppercased every name (`FmTypography.categoryRowName`);
    Stitch's real markup is plain title case, same correction §2.3 already made for
    `FmCategoryHeader`.
  - **Item-count line — new**: a `primary`-dot + "N items in list" (`onSurfaceVariant`) when
    non-zero, or a plain muted "0 items in list" (`tertiary`, no dot) plus `opacity: 0.9` on the
    whole card when zero — the old page showed no item count on this screen at all.
  - **Trailing**: `FmRowDragGrip`/`FmRowLockedBadge` reused as-is from `list_row.dart` (no Stitch
    counterpart for the locked-row concept — Stitch's own mock has no "Uncategorized" row at all,
    since it's a generic 5-category demo — flagged, not silently invented).
  - **Card shell**: `rounded-xl` (`FmRadius.card`), `surfaceContainerLowest` fill, `FmShadow.card`
    — matches the same card treatment `ShoppingListPage`'s `cardStyle: true` rows already use.
- **Scroll model — flagged deviation**: Stitch's flat HTML scrolls as a single page; here, only
  the reorderable category list scrolls on its own (`FmReorderableRowList` owns its own
  `ScrollController` and geometric hit-testing against its own viewport, see
  `reorderable_row_list.dart`'s header) — the sub-nav/banner/add-card/aisle-header stay fixed
  above it and the tip/reset footer stays fixed below. Not a pixel port of the scroll model, but
  rewriting the shared drag engine's viewport assumptions to live inside an ambient outer scroll
  was judged too risky for this round.
- **"Reset to Default Market Layout" — real product decision, flagged**: this app's data model has
  no persisted "factory" category order to restore (`ShoppingList.categoryOrder` only ever holds
  either the global category list's creation-time order or a list's own customized order — no
  third "default" concept exists anywhere). Implemented as restoring this list's order to the
  global category list's own natural (unfiltered, `CategoryRepository.getAll()`) order, with the
  locked category defensively re-pinned last — an honest "undo my per-list customization" action,
  not a fabricated no-op or a silently-omitted button.
- **Rename flow — consolidated, not rebuilt against this screen's own markup** (Stitch's mock
  never shows an edit-name UI for this screen at all — renaming stays this app's existing
  double-tap gesture, unchanged from before). The old bespoke, hardcoded-dark
  `lib/widgets/rename_category_sheet.dart` (`RenameCategorySheet`/`showRenameCategorySheet`) was
  **deleted** — it turned out to duplicate an already-built, already-tested, but previously
  zero-call-site design-system component, `FmEditCategorySheet`
  (`lib/design/lists/edit_category_sheet.dart`, spec 008). Double-tap now opens that component via
  `showFmBottomSheet`, wrapped in `Theme(data: FmAppTheme.light())` for the same gap-avoidance
  reason as this page's own shell. `FmBottomSheet`'s own shared shell styling is intentionally
  left as-is (not restyled to Stitch) — it's shared, still-live infrastructure for
  `FmListActionsSheet` too, out of scope for this round, same boundary §6 already drew around that
  sheet.
- **Toast feedback — replaced with `SnackBar`**: the old page's bespoke `_toast()`
  `Container`/`Timer` mechanism is gone; add/delete confirmations now use
  `ScaffoldMessenger.showSnackBar` (a transient system affordance, not a static screen element —
  no Stitch source needed, and simpler than reimplementing the old one-off widget).

### What changed (files)

- `lib/design/tokens/colors.dart`: added `tertiaryFixed`/`onTertiaryFixed`/
  `surfaceContainerHighest` to `FmColorScheme` (light values source-verified per above; dark
  unmaintained passthroughs).
- `lib/pages/category_management_page.dart`: rebuilt from scratch against the real markup (see
  diff above). New private `_CategoryCard` row widget. `CategoryManagementPage` gained no new
  public API — same `services`/`list` constructor params as before.
- `lib/design/list/list_row.dart`: doc comment corrected — no longer claims
  `CategoryManagementPage` composes `FmListRow`/keeps the old flat look (STITCH-HANDOVER.md §9/§10
  superseded that).
- **Deleted** `lib/widgets/rename_category_sheet.dart` (the old bespoke widget) — nothing
  references it any more; renaming now goes through the design system's existing
  `FmEditCategorySheet`.
- `test/pages/category_management_page_test.dart`: rewritten for the new UI (sub-nav content,
  locked-row badge/grip counts, swipe-vs-drag arena) — kept to pure-UI assertions only.
- **New** `test/pages/category_management_page_{navigation,rename,reorder_persist,
  reset_layout}_test.dart`: the Done-pop, rename-commit, reorder-persist, and reset-layout
  interaction tests, each split into its own single-test file per `test_support.dart`'s
  `settleRealIO`/real-I/O-interaction convention (a real-I/O interaction test must not be followed
  by another test needing real I/O in the same file — found the hard way this round: an earlier
  combined-file version intermittently failed with "no element" errors from cross-test fake-time
  -zone corruption, root-caused and fixed by the split, not by retrying).
- `test/pages/shopping_list_page_category_reorder_reflects_test.dart`: updated for the new
  sub-nav (no `AppBar`/`BackButton`, "Done" pill instead) and title-case row text.

One real layout bug caught during this round's own test-writing (not just asserted away): this
screen's fixed chrome (sub-nav + info banner + add-category card + aisle-sequence header) above
the reorderable list, combined with the new taller Stitch-styled cards, leaves too little vertical
space on the default 800×600 widget-test surface for more than the first row or two to be laid
out — `ListView.builder`'s cache extent simply never builds rows further down, and a long-press's
own press point can land within the reorder engine's auto-scroll edge threshold purely from the
compressed viewport, scrolling content out from under a test that expected it to stay put. Every
test that checks more than one row's position (or holds a long press) now sizes up to a tall test
surface (`1080×3600`), matching the precedent the original "locked row" test group already
established for the same reason.

### Live verification — DONE on `FoodManager_API35`

`adb.exe` found at `C:\Users\atSim\AppData\Local\Android\Sdk\platform-tools\adb.exe` with
`FoodManager_API35` already running (`emulator-5554`). Ran `./deploy/deploy-flutter.ps1`, then
drove the real app via `adb shell input tap`/`swipe` + `screencap`, screenshotting throughout.
Confirmed against the real "Aldi" list: sub-nav renders "ALDI" / "Manage Categories" / a green
"Done" pill; the info banner and tip footer render with the correct icon badges and copy;
icon-badge colors cycle correctly across rows (green → lavender → green → lavender → sage,
matching the five-token cycle); item-count lines show the dot+"N items in list" / muted "0 items
in list" distinction correctly; the add-category flow works end to end (tapping the "Bakery" quick
-suggestion chip filled the field and live-updated the icon preview to 🧀, tapping "Add" created
the category, showed an "Bakery added" `SnackBar`, and incremented the Aisle Sequence count 10→11);
swiping the new row deleted it (count back to 10, "Bakery moved to Uncategorized" `SnackBar`); the
locked "Uncategorized" row shows the `LOCKED` badge with no drag grip; double-tapping "Produce"
opened the light-themed `FmEditCategorySheet` pre-filled with "Produce", and the Android back
gesture dismissed it without committing a change; tapping "Done" popped back to `ShoppingListPage`
with the list's data intact. Drag-reorder and the Reset button were not independently re-verified
over raw `adb input` (a long-press-then-drag is unreliable to synthesize precisely via `adb shell
input swipe`, which interpolates linearly rather than pausing before moving) — both are covered by
dedicated, passing widget tests (`category_management_page_reorder_persist_test.dart`/
`category_management_page_reset_layout_test.dart`) that exercise the exact same gesture-arena code
via precise `tester.startGesture`/`pump` timing, which is the more reliable tool for that specific
interaction. §9/§10's status-board row is flipped to ✅ on the strength of this combined
live+automated verification, per CLAUDE.md's Definition of Done.

## 18. Settings vs `settings.html` — built, tested, and live-verified round 15, 2026-09-16

### Ground truth

`.gstack/browse-reports/stitch-check/html/settings.html`/`settings-wrapped.txt`
(`projects/5506409629029201803/screens/d78111fbc5874f6c8d9066d3d2cc3ce9`), re-downloaded fresh via
MCP and diffed byte-identical against the cache before starting (§0.2) — no drift. Same Material-3
token system as `shopping-list.html`, plus three tokens no earlier screen used:
`on-primary-fixed-variant` (`#07521F`), `secondary-fixed-dim` (`#75DAA8`), `surface-variant`
(`#D8E3FB`) — added to `FmColorScheme` this round (`lib/design/tokens/colors.dart`).

Real markup, six cards in a scrollable column under the same branded header as `ListsHomePage`
(§2.1's pattern): Account (avatar, "Signed in as" email, pulsing "Active Sync" badge, Sign out),
Shared Lists (icon badge + inline "Redeem invite code" pin-field + Join button), Amazon Alexa (mic
icon badge, "Connected" pill, masked "Amazon ID", Sync/Default-Voice-List/help/disconnect rows),
Pantry & List Behavior (5-way auto-delete segmented pills including a fictional "Never" option,
3-way Compact/Comfortable/Spacious density picker with illustrated preview swatches), Data &
Privacy (shield icon badge, description, toggle switch), and App Info & Legal (app icon, version, a
"Latest" freshness pill, Terms of Service / Privacy Policy / Open Source Licenses rows), closed
with a decorative "Mindful Kitchens" botanical affirmation line.

### Deliberate deviations from Stitch's literal content (flagged, not silent)

Every item below is a case where Stitch's mock content doesn't correspond to something real in
this app — following the established pattern (§6's honest-collaborator-pills precedent, §2.1's
per-list-vs-unified-view precedent) of restyling the real feature rather than faking Stitch's
placeholder data:

- **Auto-delete options**: Stitch mocks 5 options (Immediately/15m/1h/24h/Never, the last on a
  spanning cell). This app's real `AutoDeleteMinutes` enum has exactly 4 values (5/10/20/30
  minutes, no "never" option) — a clean 4-up segmented row, no odd span-2 cell needed. Kept the
  segmented-pill visual language; used the real values and labels.
- **Item row density**: a 1:1 real match — `ListItemSize` (small/medium/large) maps directly onto
  Stitch's Compact/Comfortable/Spacious, so this one ported almost verbatim (illustrated preview
  swatches sized off each option's real `ItemSizeSpec`).
- **Account card**: Stitch's pulsing "Active Sync" badge and stock profile photo are fictional (no
  always-on sync signal exists in this app's data model; `GoogleAccount` has no `photoUrl`).
  Dropped the badge; used an initial-letter avatar (same honest-substitution pattern as the Share
  List Sheet's collaborator rows, §6).
- **Alexa card**: Stitch's masked "Amazon ID: sarah.m\*\*\*@amazon.com" is fictional for this app —
  Alexa is linked by Google identity, not a separate Amazon account. Replaced with the real linked
  email (same as the pre-Stitch page). Icon is Stitch's own literal `mic` glyph for this screen
  (not `graphic_eq`, which is what the List Options popover uses for its own Connect Alexa row per
  §3.2 — different screens, different Stitch-authored icon choices, not reconciled across screens
  per §1's "not internally consistent" caveat).
- **App Info & Legal**: Stitch's "Latest" pill claims an update-freshness check this app doesn't
  perform — dropped rather than faked. "Open Source Licenses" is wired to Flutter's real built-in
  `showLicensePage` (genuine, zero-content-risk, auto-populated from `pubspec.yaml`). **"Terms of
  Service" and "Privacy Policy" rows are NOT included** — no such document or URL exists anywhere
  in this repo to link to, and a row that does nothing when tapped would be a broken feature, not a
  restyle. Flagged back to the user (see below) rather than fabricated or silently dropped.
- **Bottom "Mindful Kitchens" affirmation**: decorative marketing copy in Stitch's fictional voice
  ("Sprout Market") — omitted as unnecessary chrome (YAGNI), not a fidelity gap.
- **Header**: same branded eyebrow/badge/title pattern as `ListsHomePage._header` (§2.1), title
  "Settings". Stitch's own header also has a "⋮" context-menu button — omitted; this screen has no
  menu of its own actions the way a list's "⋮" does.
- **Shared Lists redemption**: Stitch's inline pin-field + Join button replaced the old
  `showJoinHouseholdSheet` modal sheet entirely (its only call site) — a genuine UX simplification
  matching Stitch's layout, not just a restyle. Real codes are 5 characters (existing
  `InviteService`/`share_list_sheet.dart` precedent), not Stitch's mocked 6-digit placeholder.

**Open question for the user**: the app needs a real Terms of Service / Privacy Policy destination
(a URL or in-app document) before those two rows can be added honestly — Play Store submissions
typically require a privacy policy link. Not blocking this round's fidelity work, but worth
tracking before the next Play Store upload.

### A real bug found and fixed along the way

Re-reading `_confirm()` (the Alexa disconnect / sign-out confirmation dialogs) and
`_changeVoiceList()` (the "choose a list for Alexa" bottom sheet) found both used `context` — the
page's own `State.context`, which sits ABOVE this page's local `Theme(data: FmAppTheme.light())`
wrapper (`build()`) — to call `showDialog`/`showModalBottomSheet`. Since those insert into the root
`Navigator`'s overlay, outside the local `Theme`, `context.fmColors` there silently fell back to
`FmColorScheme.dark()` (`FmColorSchemeContext`'s documented fallback) instead of the light palette
the rest of the page uses — the confirm dialog's body text would render in dark-theme gray on a
light dialog background. Caught by a test assertion checking the dialog body's color against the
light `onSurfaceVariant` token, which unexpectedly matched the *dark* value instead. Same class of
bug `destructive_confirm_dialog.dart` already fixed once (Delete List confirmation, §4) — applied
the identical fix: wrap the dialog/sheet's own content in its own `Theme(data: FmAppTheme.light())`.

### What changed (files)

- `lib/design/tokens/colors.dart`: added `onPrimaryFixedVariant`, `secondaryFixedDim`,
  `surfaceVariant` to `FmColorScheme` (light values source-verified via `settings.html`'s own
  `tailwind-config` dump; dark unmaintained passthroughs, same convention as every prior addition).
- `lib/pages/settings_page.dart`: full rebuild from the old dark, pre-Stitch `_section`/`_Card`/
  `_Row`/`_SelectableRow` private-widget layout to Stitch's card-based layout, keeping every real
  behavior (Alexa connect/disconnect/voice-list, FR-030 sign-out guard, join-via-code, auto-delete +
  item-size prefs, analytics toggle, version) intact — see the file's own doc comments for the
  per-section rationale. Fixed the `_confirm`/`_changeVoiceList` theming bug above.
- Deleted the entire `lib/design/settings/` directory (`settings_group`/`settings_row`/
  `settings_option_picker_sheet`/`voice_assistance_sheet`/`voice_assistant_detail`, plus their
  `.widgetbook.dart` files) — confirmed via grep this was pre-Stitch spec-008 scaffolding **never
  actually wired into any page** (the real `settings_page.dart` always used its own private
  widgets), built for a screen shape Stitch's real markup doesn't resemble. Removed their exports
  from `lib/design/design.dart` and their entries from `lib/widgetbook_main.dart` (hand-maintained,
  not generated); deleted their now-orphaned widget tests
  (`test/design/settings/{settings_group,settings_option_picker_sheet,settings_row}_test.dart`,
  `voice_assistance_sheet_test.dart`, `voice_assistant_detail_test.dart`).
- Deleted `lib/pages/join_household_sheet.dart` and its test — superseded by the inline redemption
  UI in the Shared Lists card (its only call site).
- `test/pages/settings_page_test.dart`: updated to the new widget structure (TextButton finders
  instead of InkWell-ancestor lookups, design-token color assertions instead of the retired
  `AppColors`) and fixed several tests that scrolled the (sliver-backed) `ListView` down to reach a
  lower card, then asserted on text in a now-unmounted card above the viewport — added
  `scrollUntilVisible`/scroll-back-up calls. This surfaced no product bug, just a test-authoring gap
  once the page grew tall enough that off-screen cards actually unmount (the old page was short
  enough this never came up).

### Live verification — DONE on `FoodManager_API35`

Ran `./deploy/run.ps1`, then drove the real app via `adb shell input tap`/`swipe`/`text` +
`screencap`. Confirmed: branded header ("FOOD MANAGER" eyebrow, "Settings" title); Account card
shows "Sign in with Google" while signed out; Shared Lists card's inline code field accepts input
("ABCDE" typed, uppercase-tracked display), and tapping Join with a bogus code produced the real
"We couldn't find that code. Check it and try again." error inline (not a fake/hardcoded message —
this exercised the actual `InviteService.redeemInvite` failure path); Amazon Alexa card shows
"Connect to Alexa" while unlinked; Pantry & List Behavior's auto-delete pills (tapped "5m", relabel
to "5 minutes" confirmed) and density picker (tapped "Compact", relabel + swatch-highlight
confirmed) both persist and update live; Data & Privacy toggle renders correctly; About card's
"Open Source Licenses" row (found via `uiautomator dump` after two mis-scaled tap attempts — the
row's accessibility bounds span the whole card, not just its own text line) opens Flutter's real
license page, listing "Food Manager 0.1.012" and actual dependencies (`_flutterfire_internals`,
`abseil-cpp`, `accessibility`, etc.) — confirming it's a genuine wire-up, not a dead tap. No visual
bugs, no crashes, no layout overflow. §17/§18's status-board row is flipped to ✅ on the strength of
this live verification plus the full `flutter test` suite (510 tests) passing, per CLAUDE.md's
Definition of Done.

## 19. Regression audit, round 19, 2026-09-17 — the ✅ board was individually accurate but shared chrome had regressed

The user reported inconsistencies vs. Stitch on "most pages" despite §5 showing every in-scope
screen ✅. Per this doc's own instruction not to trust ✅ at face value, re-verified live on
`FoodManager_API35` rather than re-reading old screenshots. Method: re-downloaded all 10 in-scope
screens' HTML fresh via `mcp__stitch__get_screen` (connection confirmed live) and diffed their
`tailwind-config` token dumps against what's already recorded in this doc — **no drift on the
Stitch side**, every hex/radius value matches what earlier rounds recorded. So the regression was
entirely in this app's code, not a moving target upstream. Built + installed the current
`app-redesign-shopping-list-visuals` HEAD (`1a8f043`) fresh and screenshotted every ✅ screen.

Each individual screen's own content (My Lists, Shopping List, List Options popover, Manage
Categories, Settings, Edit List Sheet) still matched its documented ground truth reasonably well
on inspection — the per-screen sections above were not lying. What was wrong sat one layer up, in
`RootShellPage` (`lib/pages/root_shell_page.dart`), which every one of those screens is hosted
inside via the persistent bottom-nav shell (T-SL-17):

1. **Bottom nav bar rendered fully dark on every single screen** — `NavigationBar.backgroundColor`
   was hardcoded to `AppColors.surfaceCard` (`0xFF1E2329`, the old pre-Stitch dark "brutalist"
   theme from `lib/theme.dart`), and the bar's icon/label colors fell back to
   `MaterialApp.theme`'s ambient dark `ColorScheme` (white-on-dark) because `RootShellPage`'s
   `Scaffold`/`NavigationBar` — unlike every individual tab page — was never wrapped in
   `FmAppTheme.light()` (the per-page pattern T-SL-12 established). Screenshotted: a near-black
   bar with white icon/text instead of Stitch's `bg-surface-container-lowest/95` light bar with
   `on-surface-variant` unselected icons/text. Since this bar is visible on every screen at all
   times, this alone is enough to make "most pages" look wrong to a human glancing at the app,
   even though each screen's own content above the bar was individually correct. This is very
   likely why round 3's original §2.6 verification didn't catch it: the shell was built in a
   later round (T-SL-17) than the nav-bar retint it references, and no round after that re-checked
   the bar's actual rendered colors live, only that labels/tab-swap behavior worked.
   **Fixed**: wrapped `RootShellPage`'s `Scaffold` in `Theme(data: FmAppTheme.light(), ...)` and
   retinted the bar via `context.fmColors` (`surfaceContainerLowest` bg,
   `onSurfaceVariant`/`primary` unselected/selected icon+label, `tertiaryFixed` selected-pill —
   the exact value `my-lists-fresh.html`'s real nav markup uses, more precise than round 3's
   `secondaryContainer` guess). Verified other tabs (Fridge/Recipes placeholders, still
   intentionally out of scope) are unaffected — they hardcode `AppColors.*` directly rather than
   reading `Theme.of(context)`, so wrapping the shell in a light theme doesn't touch them.
2. **Item-row checkboxes render as plain circles, not Stitch's rounded square, at the app's
   default density** — `list_row.dart`'s `_Checkbox` hardcoded `BorderRadius.circular(8)`
   regardless of `boxSize`. Stitch's real markup is a fixed 24px box (`w-6 h-6`) with an 8px
   corner radius (`rounded-lg`) — a 1:3 radius-to-size ratio. `FmSpacing.itemRow`'s per-density
   `checkboxSize` is 18/21/24 for small/medium/large; at the app's actual default density
   (medium, 21px), a fixed 8px radius is nearly half the box width, rendering as a full circle,
   not a rounded square — confirmed via a zoomed-in crop of a live screenshot. Since the Shopping
   List screen is the app's most-used screen and medium is the default density, most users would
   see this on every item row. **Fixed**: radius now scales with `boxSize` (`boxSize / 3`),
   matching Stitch's ratio at every density instead of only the one round 3 happened to eyeball.

### Live verification — DONE on `FoodManager_API35`

Built + installed via `./deploy/deploy-flutter.ps1`, screenshotted before/after each fix via
`adb shell screencap`. Confirmed live: bottom nav bar now renders with a light
`surface-container-lowest` fill and the pale-sage `tertiary-fixed` selected pill on every tab
(My Lists, Settings, and mid-navigation while a list is open); item-row checkboxes now render as
a visibly rounded square, not a circle, at the default (medium) density. Also spot-checked (no
further regressions found, screenshotted for the record): the List Options popover, Manage
Categories, Settings, and the Edit List Sheet — all still match their documented ground truth.
Did not re-drive every remaining ✅ screen (Share List Sheet, Delete List Confirmation, Edit Item
Drawer, Customize Category Sheet) pixel-by-pixel this round; the two bugs found are the only ones
that would need doing since they're app-shell-level fixes with no other functional changes.
**A human should still spot-check those four screens live** if further inconsistencies turn up,
since they weren't independently re-driven this round beyond the shared-chrome fix's own
verification.

`flutter test` (510 tests, full suite) and `flutter analyze` both clean after both fixes.

### Files changed

- `lib/pages/root_shell_page.dart` — wrapped `Scaffold`/`NavigationBar` in `FmAppTheme.light()`,
  retinted the bar via `context.fmColors` instead of the retired `AppColors`/hardcoded indicator
  color.
- `lib/design/list/list_row.dart` — `_Checkbox`'s corner radius now scales with `boxSize` instead
  of a fixed 8px, matching Stitch's ratio at every density.

## 20. Shopping List - Swipe to Delete & Undo Toast, round 20, 2026-09-18

The user pointed at a screen not previously in this doc's catalog: **"Shopping List - Swipe to
Delete & Undo Toast"** (`projects/5506409629029201803/screens/1087dfc3f8964a08bd0404f981a2d1e1`).
Re-enumerated `mcp__stitch__list_screens` to find it (confirmed still not renamed/removed),
downloaded fresh via `mcp__stitch__get_screen` → `curl`, cached at
`.gstack/browse-reports/stitch-check/html/swipe-undo.html`/`swipe-undo-wrapped.txt`. Its
`tailwind-config` token dump is identical to `shopping-list.html`'s (same shared M3 system, no
new tokens needed) except one raw literal the markup hardcodes outside the token system:
`text-[#ffb4ab]` on the undo toast's icon glyph.

The screen demonstrates two things: (1) the mid-swipe reveal behind a left-swiped (delete) row,
and (2) the floating undo toast shown after a delete commits. It does **not** demonstrate a
right-swipe (check-off) reveal — the user asked to mirror the delete treatment onto the existing
check-off swipe direction, which this app already had (§2's `Dismissible`, `startToEnd` toggles
purchased) but had never been restyled against any Stitch source.

### What changed

- **Swipe reveal, both directions** (`shopping_list_page.dart`'s `_swipeBackground`, used by both
  `_itemRow` and `_checkedItemRow`): previously a plain colored `Container` with a bare ✓/✕
  glyph, full-bleed behind the row (no margin/radius, ignoring the row's own rounded-card shape).
  Real markup wraps the row and its reveal in one `relative rounded-xl overflow-hidden shadow-sm`
  container — rebuilt to match: the reveal now carries the same `EdgeInsets.fromLTRB(16, 0, 16,
  8)` margin and `FmRadius.card` corner radius as `FmListRow`'s own card, a solid brand-color
  fill (`context.fmColors.red` for delete — already the real Stitch `error` #BA1A1A per §2's
  token work, no new value needed), an uppercase label ("DELETED"), and a 32×32 circular
  `Colors.white` @ 20% opacity icon badge (`Icons.delete`, white, 20px), right-aligned
  (`justify-end`) per the real markup. The check-off direction (no Stitch source for this
  direction) mirrors the same shape/pattern left-aligned, using the app's existing
  `context.fmColors.green` and `Icons.check`/"CHECKED" — consistent with the pattern rather than
  inventing new colors.
- **Undo toast** (`_toastOrUndoBar`'s `_pendingUndoItem` branch): previously an inline light
  `greenFill` banner with plain text, in the Column's own flow-adjacent styling. Real markup is a
  **dark** floating card (`bg-[#16221a]`) — intentionally off-theme, the same non-token
  standalone-palette precedent §4's Delete List confirmation dialog already established for a
  Stitch screen with its own palette, not a mistake. Rebuilt: dark rounded-xl card with a
  white-10%-alpha border and shadow, a 28px circular icon badge (`errorContainer` @ 20% opacity
  fill, `Icons.delete` in the literal `#FFB4AB` Stitch specifies — not a new named token, ported
  as the one-off hex it is in the source), bold-item-name-in-quotes + "removed" text (white,
  `RichText`/`TextSpan` for the mixed weight), a `primaryFixed`/`onPrimaryFixed` "UNDO" pill with
  an undo icon (both tokens already existed, from §6's Share List Sheet round), and a 2px
  depleting progress bar (`secondaryFixed` fill on a white-10%-alpha track) — same
  `_undoCountdownController` (4s) driving the fill as before, just restyled. Positioning
  (floating above the add-item dock, in the same `Positioned`/`Column` stack §19 already fixed a
  z-order bug for) was untouched — already correct.

### Live verification — DONE on `FoodManager_API35`

Built + installed via `deploy/deploy-flutter.ps1` (real device already booted, `run.ps1`'s
emulator-boot step skipped). Swiped left on a real item row via `adb shell input swipe`
(a slower, ~800ms swipe was needed — a fast default-duration swipe completed the dismiss before a
screenshot could catch the mid-drag reveal): screenshotted the red "DELETED" reveal mid-swipe,
matching `swipe-undo.html`'s reveal pixel-for-pixel (color, right-aligned label + circular
white/20%-fill icon badge, clipped to the row's rounded corners). A first attempt at catching the
undo toast came back empty on two separate deletes — turned out to be a false alarm: the
`Duration(seconds: 4)` undo window had already elapsed by the time each screenshot fired (adb
round-trips plus manual `Start-Sleep` calls ate the window). A rapid burst of screenshots (200ms
apart) immediately after a third swipe caught it: the dark toast, icon badge, `"Bread" removed`
text, green "UNDO" pill, and depleting progress bar all rendered exactly as designed and matching
`swipe-undo.html`. The check-off (right-swipe) reveal was not independently re-driven live this
round — it shares the exact same `_swipeBackground` builder the delete direction was just
live-verified through, with only the color/icon/label arguments differing, and has no Stitch
source to diff against regardless.

`flutter test` (511 tests, full suite) and `flutter analyze` both clean.

### Files changed

- `lib/pages/shopping_list_page.dart` — `_swipeBackground` rebuilt (icon badge, uppercase label,
  card-matching margin/radius, direction-aware alignment) with its two call sites
  (`_itemRow`/`_checkedItemRow`) updated to the new icon/label params; `_toastOrUndoBar`'s
  `_pendingUndoItem` branch rebuilt as the dark floating toast card described above.
- `.gstack/browse-reports/stitch-check/html/swipe-undo.html`/`-wrapped.txt` — cached ground truth
  (gitignored working-tree scratch, not committed — same convention as every other cached screen
  in this doc).

