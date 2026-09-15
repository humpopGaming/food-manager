# Handover: Shopping List redesign does not match Google Stitch

**Written for:** the next agent/session picking up `app-redesign-shopping-list-visuals`
(or a follow-up branch) to bring the Shopping List screen in line with the actual Stitch
mockup — not the version built in round 2 of this spec.

**Why this doc exists:** round 2 (T-SL-12 through T-SL-19, see `tasks.md`) was built mostly
from a single compressed, small screenshot of the Stitch canvas
(`.gstack/browse-reports/stitch-check/screenshots/after-copy.jpg`) plus written gap-analysis
notes in `tasks.md`, because the `stitch` MCP server was reported as "never connected" in
that session. It **is** connected now (see below) and gives direct access to Stitch's real
generated HTML/CSS — not just a screenshot. Pulling the real source revealed the round-2
build has real, specific mismatches with Stitch, not just rough approximations. This doc
lists them precisely so they can be fixed without re-guessing from screenshots.

**Do not re-litigate the DESIGN.md-vs-Stitch decision.** Round 2 already checked in with the
user twice on "Stitch vs `DESIGN.md`" conflicts (row shadows, add-bar radius) and the user
said follow Stitch both times — see `tasks.md`'s T-SL-14/T-SL-15 entries. Treat that as
settled; this doc is about Stitch-fidelity, not re-opening the DESIGN.md question.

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

The three screens this doc is about (all in project `5506409629029201803`):

| Title | Screen resource name |
|---|---|
| Shopping List - Sprout Market | `projects/5506409629029201803/screens/1a4df6c900bc4bd1ad83c2d8e004182d` |
| Shopping List - Context Menu Open | `projects/5506409629029201803/screens/947067c7acd14f96999a5224735184f9` |
| Delete List Confirmation - Sprout Market | `projects/5506409629029201803/screens/bec6b4165da8479080f172a6274a8ee2` |

Downloaded copies of their HTML + screenshots are already saved in this repo (gitignored
working-tree scratch, not committed) at
`.gstack/browse-reports/stitch-check/html/{shopping-list,context-menu,delete-confirm}.html`
and matching `.png` screenshots, plus `*-wrapped.txt` fold'd copies — re-download if they're
gone, but they're a good starting point.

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

### 2.1 App bar — **biggest structural mismatch, read this first**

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

### 2.2 Filter chips

Matches round 2's structure reasonably well: pill buttons, `data-filter="all|produce|dairy|
pantry"`, selected = filled `bg-primary text-on-primary`. Difference: **unselected chips use
`shadow-sm`, not a border** (`bg-surface-container-lowest ... shadow-sm`, no border class at
all). Round 2's `FmCategoryFilterChips`/`FmChip` likely still draws a border on the
unselected state — check `lib/design/core/chip.dart` and switch to a shadow if it's currently
a border.

### 2.3 Category header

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

### 2.4 Item row + checkbox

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

### 2.5 Add-item control — currently a completely different pattern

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

### 2.6 Bottom nav

Real: `format_list_bulleted` / "My Lists", `kitchen` / "Pantry & Fridge", `menu_book` /
"Recipes", `settings` / "Settings". Selected tab: `text-primary` + a pill background behind
just the icon (`bg-secondary-container/60`), not a filled pill behind icon+label together.

Round 2's `RootShellPage` (`lib/pages/root_shell_page.dart`) built: `Icons.list_alt` /
"List", `Icons.kitchen_outlined` / "Fridge", `Icons.menu_book_outlined` / "Recipes",
`Icons.settings_outlined` / "Settings" — icon choices are close enough (outlined variants of
the same concepts), but **labels should be "My Lists" and "Pantry & Fridge"**, not "List" and
"Fridge" — easy fix, and ties back into §2.1's open question about whether "My Lists" is
this app's real per-list screen title too.

## 3. List Options sheet vs `context-menu.html`

Structurally already close (icon + title + description rows, a green "VOICE" badge, a
separated red destructive row — this was built correctly in round 1). Two real differences
found in the real markup:

- **Each row's leading icon sits inside its own colored rounded-square badge**
  (`w-9 h-9 rounded-xl bg-surface-container text-primary`, and for the destructive row
  `bg-error-container/50 text-error`) — round 1's `FmListOptionRow` (per the screenshot taken
  during T-SL-18) renders bare icons with no badge background at all.
- **The sheet itself is fully light** (`bg-surface-container-lowest`-family throughout) —
  this is the exact gap already logged in `tasks.md`'s T-SL-18 entry (sheets/dialogs opened
  from `ShoppingListPage` still render in the app's ambient dark theme because they attach to
  the root `Navigator`'s `Overlay`, not inside the page's local `Theme` wrapper). Fixing that
  theming gap is a prerequisite for this sheet (and the delete dialog below) to look right at
  all — cosmetic fixes to icon badges won't matter until the sheet renders light in the first
  place.

## 4. Delete List confirmation vs `delete-confirm.html`

Structurally this already matches well (icon badge, title, subtitle, filled red confirm
button, neutral pill cancel, no checkbox) — round 1 built this correctly. Remember **this
screen uses its own different, non-token raw-Tailwind palette** (§1's caveat) — `rose-600`
button, `rose-50` icon wash, `slate-100`/`slate-700` cancel button, `#f8faf7` page backdrop —
do not try to reconcile these hex values against the `primary`/`error`/`surface-container-*`
tokens from §2; they're simply a different palette Stitch generated for this one screen.
Recommend mapping `rose-600`→this app's `red`/`error` token and `slate-*`→`textSecondary`/
`border`-family tokens rather than porting the raw hex literals into `colors.dart`. Same
theming-gap prerequisite as §3 applies here too (currently renders dark).

## 5. Suggested priority order for the next agent

1. **Flag §2.1's per-list-vs-unified-view question to the user first** — it changes whether
   "restyle the app bar" even means the same thing as it did in round 2.
2. Fix the sheet/dialog light-theming gap (T-SL-18's logged finding) — nothing in §3/§4 can
   be verified visually until this is done.
3. Category header: remove uppercase, remove the green rule, add the icon badge + "N items"
   pill (§2.3).
4. Item row: checkbox fill/radius, checked-state color token, qty pill badge (§2.4).
5. Remove the T-SL-16 category "tray" bordering entirely; replace with plain spacing (§2.4).
6. Rebuild the add-item control as a floating dock (§2.5) — the biggest single piece of work
   here.
7. Chip border→shadow (§2.2), bottom-nav labels (§2.6), list-options icon badges (§3) — small
   polish items.
8. Re-verify everything on `FoodManager_API35` against fresh screenshots of the real Stitch
   HTML (render it in a browser or reuse the screenshots already saved alongside this doc),
   not against the compressed canvas screenshot round 2 used.
