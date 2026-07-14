# Food Manager — Visual Design Spec

**Status**: Implemented (retroactive, second pass — derived by fully decoding `specs/design/design.html`'s bundled source rather than guessing. The first version of this document, written before the decode, was incorrect — light theme, deep-green/yellow — and has been replaced.)

A design specification for the look and feel of the Food Manager mobile app (Android, .NET MAUI).

---

## 1. Target User

A tech-comfortable adult (25–45) who uses the app one-handed while pushing a grocery cart.
Prioritise speed, scannability, and one-handed reachability over feature discoverability.

---

## 2. Visual Personality

**Dark, dense, data-forward** — closer to a trading/finance app (think Binance) than a lifestyle app. Flat dark surfaces, a single mint-green accent used consistently for every "positive/active" affordance, monospace numerals, sharp corners on structural elements with circular pill buttons reserved for primary submit actions.

---

## 3. Colour Palette

| Role | Colour | Hex | XAML resource key |
|---|---|---|---|
| App background | Near-black | `#0b0e11` | `AppBackground` |
| Card / row surface | Dark slate | `#1e2329` | `SurfaceCard` |
| Raised chip surface | `#14181c` | `SurfaceRaised` |
| Sunken surface (checked-section header) | `#0d1013` | `SurfaceSunken` |
| Border (strong) | `#2b3139` | `BorderStrong` |
| Border (subtle, row dividers) | `#1a1f24` | `BorderSubtle` |
| Primary accent (checks, checkboxes, left-border accent, progress, CTAs, Done text) | Mint green | `#1FD07A` | `Primary` |
| Disabled/dim accent (submit button when input is empty) | Dark green | `#1b3b2c` | `AddDisabled` |
| Danger (delete swipe zone) | Red | `#f6465d` | `DangerColor` |
| Numeric highlight (version, previously category counts) | Muted yellow | `#FCD535` | `AccentYellow` |
| Text primary | Off-white | `#eaecef` | `TextPrimary` |
| Text secondary | `#9aa3af` | `TextSecondary` |
| Text muted | `#707a8a` | `TextMuted` |
| Text faint | `#5a6270` | `TextFaint` |
| Text faintest (grip icons, locked chip icon) | `#454b54` | `TextFaintest` |
| Text on accent (icons/labels drawn on the green fill) | `#181a20` | `OnAccentText` |

There is **no light theme** in the source design — it renders on a single fixed dark palette regardless of system theme.

---

## 4. Typography

| Role | Style |
|---|---|
| Category headers, category-management names | Bold, uppercase, `1.2px` letter-spacing, white (or `TextFaint` when locked) |
| Item names | Semi-bold, `TextPrimary`; `TextStruck`/`TextMuted` + strikethrough when struck/checked |
| Quantities, counts, version number | `JetBrains Mono` (bundled font), tabular numerals |
| Section labels ("ABOUT", "CHECKED ITEMS", etc.) | 12px bold uppercase, `1.2px` spacing, `TextMuted` |
| Empty state ("Nothing to grab.") | 40px bold, white, with only the trailing full-stop underlined in green |

---

## 5. Shape Language

- **Sharp (0px) corners everywhere structural**: rows, cards, inputs, checkboxes, swipe zones.
- **Circular pill exceptions**: the "+" add-item/add-category submit buttons (56×48, fully rounded), the quantity stepper `-`/`+` buttons (14px radius, not fully round), and unit-selection chips (fully pill-shaped).
- **Edit-item bottom sheet**: rounded top corners only (`16px,16px,0,0`), sharp elsewhere.

---

## 6. Shopping List Screen

### Progress bar
- 3px bar directly under the (hidden) top bar, green fill over a dark track, width proportional to checked/total.

### Category Headers
- **Flat, not a banner** — same background as the page (`AppBackground`), just a 3px green bottom border under a bold white uppercase label. No item-count badge is rendered.

### Item Rows
- Background matches the page (`AppBackground`), separated only by a 1px subtle bottom border.
- **Persistent 3px green left-border accent** on every unchecked row (removed when checked).
- Square (21–24px depending on item-size setting) checkbox: transparent + grey (`Gray300`) outline unchecked, solid green + white check glyph when checked.
- Name (bold) + quantity (monospace, muted) on the same baseline; note on its own line below in muted text.
- A visible 6-dot grip icon at the right edge of every unchecked row (hidden once checked — checked rows aren't reorderable).
- Swipe-left reveals a red icon-only delete zone (✕); swipe-right reveals a green icon-only check zone (✓) — no text labels in either zone.

### Checked Items
- Collapsed into a single "(N) Show/Hide checked items" row on a sunken (`SurfaceSunken`) background, with a chevron that flips on expand/collapse.
- Expanded section opens with a small "All checked items are auto deleted" caption, then the checked rows (grey, strikethrough, still swipe-to-delete/tap-to-uncheck, not draggable).

### Empty / All-done States
- **Nothing to grab.** (zero items at all): large (40px) bold white headline, only the final period underlined in green.
- **Everything's grabbed.** (all items checked): a small, quiet grey line — not a headline — shown once the checked section exists and no active items remain.

### Add Item Bar
- Text input is **always visible** (not revealed by a separate "Add Item" button tap) next to a circular "+" button that's dark green when the field is empty and bright green once there's text to submit.

---

## 7. Toasts

Two distinct visual styles, both anchored just above the add-item bar:

1. **"Sorted into" toast** (shown after adding an item): dark card (`SurfaceCard`/`BorderStrong`), a green sparkle icon, the message, and a bold green uppercase action word — **"AI"** — right-aligned. No countdown bar, auto-dismiss ~2.5s.
2. **"Info" toast** (category added / category moved to Uncategorised): same dark card, a green checkmark icon, plain message, no action word. Auto-dismiss ~2.5s.
3. **Undo toast** (after deleting an item): solid green background, bold dark (`OnAccentText`) message + "UNDO" action, dark shrinking timer bar underneath, 4s window.

---

## 8. Categories Screen

- Header hint: "TAP TO EDIT" in small muted uppercase.
- Each row: bold uppercase category name, edit pencil + drag-grip on the right (both hidden for the locked row).
- The locked **Uncategorised** row sits on a slightly raised (`SurfaceSunken`) background with dimmed text and a **"🔒 LOCKED"** chip (dark chip, grey icon+text) in place of the edit pencil — no drag, no swipe-delete.
- Swipe-left on any other row reveals a red icon-only delete zone; releasing deletes immediately (no confirmation dialog), reassigns its items to Uncategorised, and shows an info toast.
- Add-category bar mirrors the Shopping List add bar exactly (always-visible input + circular green submit button).

---

## 9. Settings Screen

- **No drill-down navigation** — every option is shown inline on the Settings screen itself as a list with a checkmark on the currently-selected row.
- Sections: **About** (read-only version, shown in `JetBrains Mono` + yellow), **Checked items** (the 5/10/20/30-minute auto-delete choice, with a one-line description above the option card), **List item size** (Small/Medium/Large, same pattern).
- Selected option row: bold, bright (`TextPrimary`) text + a green checkmark. Unselected rows: regular weight, `TextSecondary`.

---

## 10. Edit Item Bottom Sheet

- Opened via double-tap on an item's name/note; dismissible by dragging the handle down, tapping the backdrop, or "Done".
- "Done" is a plain green bold **text** label top-right — not a button.
- Fields: plain name input; a floating-label "QUANTITY" box (label above value, no border between them) paired with two 14px-rounded green stepper buttons (±1); a plain unit input; four pill-shaped unit-quick-select chips (L, kg, mL, g); a plain note input.
- All inputs are dark (`AppBackground`) boxes with a 1px `BorderStrong` outline, sharp corners (unlike the sheet's own rounded top).

---

## 11. Bottom Navigation Bar

- 3 tabs: Shopping List · Categories · Settings.
- Flat dark background (`AppBackground`), 1px top border.
- Active tab: green icon + label. Inactive: `TextFaint` icon + label. No pill/indicator behind the active tab.

---

## 12. Interaction Summary

| Gesture | Result |
|---|---|
| Tap checkbox | Checks/unchecks the item, moves it into/out of the collapsed checked section |
| Single tap name/note | Strikethrough toggle (independent of checked state) — item stays put |
| Double tap name/note | Opens the edit-details bottom sheet |
| Swipe right | Reveals green check icon zone; releases to check the item off |
| Swipe left | Reveals red delete icon zone; releases to delete (undo toast follows) |
| Long-press + drag (item) | Reorders within its category (or re-categorises via drop-on-category/drop-on-item) |
| Long-press + drag (category row) | Reorders categories, reflected in Shopping List section order |
| Swipe left (category row) | Deletes the category immediately, reassigning its items to Uncategorised |
| Type in bottom bar, tap "+" or press Enter | Adds item; on-device model assigns category, "Sorted into"/AI toast confirms it |

---

## 13. Design Principles

1. **Speed over beauty** — every tap, swipe, and read must be faster than the last app the user tried.
2. **One-handed first** — primary actions reachable from the bottom third of the screen.
3. **Legible in the dark** — high-contrast text on near-black surfaces, a single accent color used consistently so the eye always knows what's actionable.
4. **No clutter** — checked items collapse and eventually auto-delete, deleted items disappear (with a brief undo window), empty states say one thing.

---

## 14. Known Implementation Gaps

- Real vector icons (checkmark, trash, lock, sparkle, arrow, grip) from the design were approximated with Unicode glyphs (✓, ✕, 🔒, ✦, ⠿) rather than reproduced as custom SVG/`Path` shapes — a faithful icon set is a follow-up if pixel-perfect fidelity matters.
- `JetBrains Mono` is bundled and applied to quantities/version/settings values; not yet threaded through every numeric label in the app (e.g. category counts, which the design computes but doesn't actually render).
- List item size (Small/Medium/Large) is persisted but does not yet resize row padding/font scale in the templates — same gap noted in the prior functional spec.
