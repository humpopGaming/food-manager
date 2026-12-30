---
# gstack: design-md-format=spec
name: Food Manager
description: A calm, warm, one-handed grocery companion — quiet enough that the AI feels like it thought of everything.
colors:
  primary: "#2F7D5D"          # herbal green — every primary action, checked checkbox
  on-primary: "#FFFFFF"
  primary-hover: "#245F47"
  surface: "#FFFFFF"          # cards, sheets, the add bar
  canvas: "#FAF7F2"           # warm paper — the app background
  canvas-sunk: "#F1ECE1"      # progress-bar track, inset wells
  text: "#33302A"
  text-strong: "#22201C"      # headings, item names
  text-muted: "#7C766A"       # notes, secondary rows
  text-faint: "#A79F90"       # placeholders, disabled, chevrons
  border: "#E7E1D5"           # row dividers, hairlines
  border-strong: "#D8D0C0"    # input outlines, phone-frame edges
  accent: "#C07E1E"           # amber — struck-through / noted item state only
  accent-wash: "#F6ECD9"
  success: "#2F7D5D"          # same hue as primary; "on the list" pill
  success-wash: "#E4EFE8"
  warning: "#C07E1E"
  error: "#C0473B"            # clay red — delete only
  error-wash: "#F6E3E0"
typography:
  display:
    fontFamily: "Bricolage Grotesque"
    fontWeight: 700
    fontSize: "clamp(1.6rem, 6vw, 2.5rem)"
    letterSpacing: "-0.02em"
  title:
    fontFamily: "Bricolage Grotesque"
    fontWeight: 600
    fontSize: "1.0625rem"
    letterSpacing: "-0.01em"
  body:
    fontFamily: "Hanken Grotesk"
    fontSize: "0.9375rem"
    lineHeight: 1.45
  label:
    fontFamily: "Hanken Grotesk"
    fontWeight: 700
    fontSize: "0.6875rem"
    letterSpacing: "0.16em"
  mono:
    fontFamily: "Hanken Grotesk"
    fontFeature: "tnum lnum"
rounded:
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "20px"
  full: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  2xl: "32px"
  3xl: "48px"
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.md}"
  button-primary-hover:
    backgroundColor: "{colors.primary-hover}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.text}"
    borderColor: "{colors.border-strong}"
    rounded: "{rounded.md}"
  button-danger:
    backgroundColor: "{colors.error-wash}"
    textColor: "{colors.error}"
    rounded: "{rounded.md}"
  input:
    backgroundColor: "{colors.canvas}"
    borderColor: "{colors.border-strong}"
    textColor: "{colors.text}"
    rounded: "{rounded.md}"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    rounded: "{rounded.lg}"
  item-row:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-strong}"
    dividerColor: "{colors.border}"
  checkbox-idle:
    borderColor: "{colors.border-strong}"
    rounded: "{rounded.sm}"
  checkbox-checked:
    backgroundColor: "{colors.primary}"
    borderColor: "{colors.primary}"
  category-header:
    textColor: "{colors.text-muted}"
  add-bar:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
  toast:
    backgroundColor: "{colors.text-strong}"
    textColor: "{colors.surface}"
    rounded: "{rounded.md}"
  pill-on-list:
    backgroundColor: "{colors.success-wash}"
    textColor: "{colors.primary-hover}"
  pill-struck:
    backgroundColor: "{colors.accent-wash}"
    textColor: "{colors.accent}"
---

# Food Manager

## Overview

**Creative North Star:** A calm, warm, one-handed grocery companion. A shopping
list is glanced at — in a shop, in motion, under bad fluorescent light — not
studied. Every choice serves that glance and the feeling of "that was
effortless," so the on-device AI reads as quietly competent rather than
showy.

**Product context:** Food Manager is an Android (v1) Flutter app: a single
shopping list with on-device AI (TinyBERT-4, ONNX) that sorts each Item into a
user-defined Category. Local-first — network-free until a list is shared.
Peers in the category: AnyList (clean, minimal), Bring! (colourful, playful),
Apple Reminders / OurGroceries (system-calm). Project type: consumer utility
app, not a dashboard, not a marketing surface.

**Mode per surface:**
- Shopping List — **Operate.** Scanned and acted on. Information design over
  typography: state (active / struck / checked) must read at a glance.
- Settings, sheets (edit item, share, categories) — **Operate.** Grouped,
  predictable, low-chrome.
- Empty states, first-run, onboarding — **Experience.** The one place the
  display face and generous space are allowed to carry a moment.

**Reference sites / apps:** AnyList, Bring!, Apple Reminders, Todoist,
OurGroceries. 2026 direction reference: calm neutrals + one confident accent,
generous whitespace, bold-but-readable type, dark mode as an option not a
default.

**Key characteristics (first five seconds):**
- Warm off-white ground, not black. It reads under supermarket glare.
- One green. It's the only colour doing work; everything else is warm neutral.
- Roomy rows, hairline dividers, real space between categories.
- Headings have a little character (Bricolage Grotesque); everything you touch
  is a clean grotesque (Hanken).
- No monospace anywhere.

**Supersedes:** the `Food Manager.dc.html` Claude Design prototype
(project `766524e8-...`) and its dark, financial-terminal palette. That
prototype was the ground truth for `lib/design/tokens/*` up to 2026-09-09;
from this file's date, **DESIGN.md is the source of truth** and the prototype
is historical. The token *architecture* in `lib/design/` (`FmColorScheme`
`ThemeExtension`, `FmDensity`, the component library, the widgetbook) is kept
— only the values change.

## Colors

**Strategy:** Restrained — one accent (`primary` green) plus a warm neutral
ramp. Colour is rare and meaningful. `accent` (amber) and `error` (clay red)
are semantic, not decorative, and never borrow the primary's visual weight.

**Light or dark:** Light by default — decided by the use scene: a phone held
at arm's length in a brightly-lit shop. Dark mode ships and is a genuine
redesign (warm charcoal `#17160F` canvas, `#201E16` surfaces, green lifted to
`#4FB185` and amber to `#D9A24B` for contrast on the dark ground) — never a
lightness inversion of the light palette.

**Named rules:**
- `primary` carries every affirmative interaction: the add button, the
  checked checkbox fill, text cursors/selection, primary buttons, active
  links. Nothing else is green.
- Emphasis is weight and size, never colour. A heading is not green.
- Text that asks for consent or says what happens to someone's data uses the
  `onSurfaceVariant` token, never the fainter `outline`: it must meet 4.5:1.
- `accent` (amber) means exactly one thing: an Item that has been
  **struck through** (single tap, "noted but keeping it"). The strike line
  itself is amber; the name goes to `text-faint`.
- `error` (clay red) means exactly one thing: **Delete**. Swipe-to-delete
  background, "Delete list" confirm button. Never a general "danger" accent.
- Neutrals derive from a warm base (hue bias toward the paper ground, ~40°),
  not pure grey. `canvas` → `surface` is a lift *up* (paper to white), the
  same direction the dark palette lifts `canvas` → `surface`.
- Checked (removed-from-active) vs struck (amber) vs active are three
  distinct visual states and must never collapse into two.

## Typography

**The world:** interface and environmental signage — where a grocery label,
a wayfinding sign, and a phone UI all live. Both faces come from there.

- **Bricolage Grotesque** (display / title) — a contemporary grotesque with
  slightly irregular, humanist details. Warm without being cute. Used *only*
  at display and title sizes: empty-state headlines ("Nothing to grab."),
  screen titles, sheet headers, the single large share-code number. Never in
  a row, never below ~17px. Not on any overused-as-display list.
- **Hanken Grotesk** (body / label / numerals) — a clean grotesque built for
  signage and small UI text; excellent at 13–16px. Everything operable: item
  names, notes, every button, every settings row, category headers (700,
  +0.16em, uppercased by the widget). Quantities use Hanken with
  `font-variant-numeric: tabular-nums lining-nums` — **no separate monospace
  family is bundled.** The previous JetBrains Mono dependency is dropped;
  quantities in a shopping list ("2", "500 g", "12") are read, not scanned
  in columns.

**Loading:** both are SIL OFL 1.1. Bundle static TTFs for the weights
actually used — Bricolage 600/700, Hanken 400/500/600/700 — under
`fonts/`, family names `"Bricolage Grotesque"` / `"Hanken Grotesk"`,
same pattern as the current Inter/JetBrains setup. Ship the licence files.

**Scale:** display `clamp(1.6rem…2.5rem)` → title `17px` → body `15px`
(Spacious density) → label `11px`. Levels differ by more than a weight; a
heading is never within a step of body size.

**Overused-list exceptions:** none taken. Inter (current body font) is
retired. Hanken Grotesk is not on the "fine as body/UI" exception list but
also not on the overused list — it is a deliberate, verified pick.

## Layout

- **Single scrolling column.** Max content width is the device width; no
  multi-column anywhere. Items are grouped under uppercase category headers
  in the Shopping List; Settings is grouped cards under uppercase eyebrows.
- **Density:** the app's `FmDensity` lever has five steps: Tiny, Extra
  compact, **Compact (the default)**, Comfortable and Spacious (issue #171).
  Tap targets are ≥48dp at every step, whatever the visual size; the smaller
  steps give up padding and gaps, never touch area. The choice applies to
  every page: the Shopping List takes each step's full measurements, and other
  pages' rows, cards and gaps scale their vertical spacing (`context.fmDense`
  / `context.fmSpace`, with Comfortable as the designed size). Settings offers
  it on the List view page as a slider with a live sample row.
- **Rhythm:** the spacing scale has a clear large step and small step —
  `2xl` (32px) / `xl` (24px) *between* category groups, `md` (12px) /
  `sm` (8px) *within* a row. Dead space between sections is intentional, not
  filler.
- **What breaks the grid on purpose:** the empty state centres its display
  headline and pushes the add bar to the bottom — the only centred text in
  the app. Everything else is left-aligned.
- The add-item bar is pinned to the bottom of the Shopping List, on
  `surface`, above a hairline `border`.

## Elevation & Depth

Depth is a soft shadow with a **real vertical offset** plus a warm tint —
never a zero-offset glow, never a hard black drop shadow.

- Cards / grouped rows: `0 1px 2px rgba(40,34,20,0.04), 0 8px 24px rgba(40,34,20,0.06)`.
- Bottom sheets: a taller upward shadow, `0 -18px 40px rgba(40,34,20,0.14)`.
- Lifted (mid-drag) row: a deeper version of the card shadow, still offset
  down, plus the existing `1.03` lift scale.
- Dark mode uses the same offsets with higher-alpha black.
- The add bar and category headers separate by a 1px `border`, not a shadow.

## Shapes

Radius hierarchy, smallest to largest:
- `sm` 8px — checkbox, chips, small inline controls.
- `md` 12px — inputs, buttons, the add-item field and submit button
  (both the same radius — corrects the old pill-shaped submit button).
- `lg` 16px — cards, grouped settings blocks, confirm dialogs.
- `xl` 20px — bottom sheets (top corners only).
- `full` — the "on the list" / "struck" status pills, and nothing else.

Nested elements: inner radius = outer radius − gap. A control inside a
`lg` (16px) card with 12px padding gets a `sm` (≈8px, rounded from 4px)
radius, not another 16px.

## Components

Token groups are in the front matter. States every interactive component
must define:

- **button-primary:** idle `primary` / hover+pressed `primary-hover` /
  disabled `text-faint` on `canvas-sunk` / focus-visible 2px `primary`
  outline offset 2px. The label never changes colour.
- **checkbox:** idle = 2px `border-strong` outline, `sm` radius, transparent
  fill. Checked = `primary` fill + `primary` border + white glyph. The
  transition is a quick fill, ≤120ms.
- **item-row:** name in `text-strong` 600. Struck = amber strike line, name
  to `text-faint`, checkbox unchanged. Checked = name to `text-faint`, moved
  to the collapsed "checked" section. Swipe-left reveals `error` background +
  delete glyph; past threshold, row animates out and a toast with Undo
  appears.
- **input / add-bar field:** `canvas` fill, `border-strong` outline,
  `text` value / `text-faint` placeholder, `md` radius. Focus = `primary`
  outline.
- **card / grouped settings block:** `surface` fill, `border` hairline,
  `lg` radius, rows inside separated by a `border` divider (not gaps).
- **toast:** `text-strong` fill, `surface` text, `md` radius, rises from the
  bottom (180ms). Undo variant carries a 4s linear countdown bar in
  `primary`.
- **category-header:** `text-muted`, label type (700 / +0.16em / uppercase),
  optional active-item count on the right in the same colour.

What never changes: the accent is always `primary` green; semantic amber/red
keep their single meanings; every tap target clears 48dp.

## Do's and Don'ts

**Do:**
- Use `primary` green for exactly one action per view — the affirmative one.
- Keep Bricolage Grotesque at title size and up; use Hanken for anything in
  a row or a control.
- Put real space between category groups (`xl`–`2xl`); let the list breathe.
- Show quantities with `tabular-nums lining-nums` on the body font.
- Design the struck, checked, empty, loading, and long-name states of every
  row — not just the happy path.

**Don't:**
- Don't reintroduce a second accent (no yellow, no neon green). The old
  Binance yellow `#FCD535` is retired.
- Don't bundle or reach for a monospace font.
- Don't ship a dark-mode palette that is a lightness inversion — redesign
  the surfaces.
- Don't use colour for emphasis or hierarchy — use weight and size.
- Don't put a 3px coloured rail on a row to signal state; use the amber
  strike, the checkbox fill, or a pill.
- Don't centre body text or headings anywhere except the empty state.
- Don't let a heading land within one step of body size.

## Motion

- **Approach:** minimal-functional, with one authored moment.
- **Easing:** enter `ease-out`, exit `ease-in`, move `ease-in-out` /
  `cubic-bezier(.2,.8,.2,1)` for reorder displacement.
- **Duration:** micro 50–120ms (checkbox fill, button colour), short
  150–250ms (row move, toast, chevron rotation, progress bar), medium
  250–400ms (sheet open/close). Nothing longer. No page-load choreography.
- **The one authored moment:** *the categorisation settle.* On add, the Item
  appears at the top of the list instantly at full opacity — no spinner. When
  the on-device model returns a Category (~120ms typical), the row slides
  (200–250ms `ease-out`) into its group and a new category header fades in if
  needed. If the model is slow, the row sits at the top under a quiet
  "Sorting…" label until it resolves — never a blocking state. This is where
  the app earns "it just knew."
- Respect the OS reduce-motion setting: the settle becomes an instant
  position change, the toast a fade.

## Decisions Log
| Date | Decision | Rationale |
|------|----------|-----------|
| 2026-09-09 | Initial design system created | `/design-consultation`: research (AnyList, Bring!, Reminders; 2026 calm-neutral direction) + first-principles read that a glanced-at, in-shop, one-handed list wants the opposite of the existing financial-terminal aesthetic. Memorable thing: "that was effortless." |
| 2026-09-09 | Light theme by default; dark redesigned not inverted | Use scene: phone at arm's length under supermarket lighting. |
| 2026-09-09 | Single herbal-green accent `#2F7D5D`; retire Binance yellow + neon green | Restrained colour strategy; one action per view carries the accent. |
| 2026-09-09 | Amber `#C07E1E` for the struck-through state | Reads as a deliberate mark rather than "dimmed/disabled" grey. |
| 2026-09-09 | Bricolage Grotesque (display) + Hanken Grotesk (body/UI); retire Inter | Faces from the signage/interface world; display face adds warmth at headline size only. |
| 2026-09-09 | Drop JetBrains Mono; quantities use Hanken tabular lining figures | Shopping quantities are read, not column-scanned. One fewer bundled font. |
| 2026-09-09 | DESIGN.md supersedes the `Food Manager.dc.html` prototype as source of truth | Prototype encoded the old aesthetic; token architecture in `lib/design/` is kept, values change. |
