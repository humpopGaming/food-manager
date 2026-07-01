# Food Manager — Visual Design Spec

A design specification for the look and feel of the Food Manager mobile app (Android, .NET MAUI).
This document is intended to be fed into a UI design tool to produce high-fidelity mockups.

---

## 1. Target User

A tech-comfortable adult (25–45) who uses the app one-handed while pushing a grocery cart.
Prioritise speed, scannability, and one-handed reachability over feature discoverability.

---

## 2. Visual Personality

**Bold / Modern / Brutalist**

Strong geometry, sharp corners, high contrast, confident typography. No decorative illustration.
The app should feel fast and decisive — not cute or playful.

---

## 3. Colour Palette

| Role | Colour | Hex (approx) |
|---|---|---|
| Primary | Deep Green | `#1B5E20` |
| Background | White | `#FFFFFF` |
| Accent / CTA | Electric Yellow | `#FFD600` |
| Text (primary) | Near-black | `#121212` |
| Text (secondary / collected items) | Light grey | `#9E9E9E` |
| Strikethrough line | Deep Green | `#1B5E20` |

---

## 4. Typography

| Role | Style |
|---|---|
| Category headers | Bold display weight, Inter or DM Sans, white on deep green |
| Item names (active) | Regular weight, Inter or DM Sans, near-black |
| Item names (collected) | Regular weight, light grey, thin green strikethrough |
| CTAs / Buttons | Bold, all-caps or sentence case, electric yellow |
| Empty state | Large bold display, deep green |

---

## 5. Shape Language

- **All corners: sharp (0px radius)** — brutalist, confident, bold
- **Exception: pill-shaped primary CTA buttons** — the electric yellow action button is fully rounded to contrast against the sharp structural elements and draw the eye

---

## 6. Shopping List Screen

### Category Headers
- Full-width deep green banner
- White category name in bold display weight, left-aligned
- Electric yellow badge on the right showing item count (e.g. "3")

### Active Items
- White background card with sharp corners
- Item name in near-black, regular weight
- Left edge: thin left-border accent in electric yellow (optional, to indicate active state)

### Collected Items (Strike-through)
- Triggered by **tapping** an item
- Thin green strikethrough line through the item name
- Item name text turns light grey
- Item remains in place in the list (does not move)
- Can be un-tapped to restore

### Deleting Items (Swipe)
- Triggered by **swiping** an item off screen
- Item slides and disappears entirely
- An **undo toast** appears immediately after (see Section 8)

---

## 7. Inline Add Item Bar

- Pinned to the bottom of the screen, directly above the bottom navigation bar
- Sharp-cornered text input field, full width
- Electric yellow pill-shaped send/add button on the right
- Placeholder text: "Add an item…"
- On submit: AI auto-categorises the item; user can override later

---

## 8. Undo Toast

Appears immediately after an item is swiped (deleted).

- Position: bottom of screen, above the Add Item bar
- Background: Electric yellow
- Text: "Undo" in deep green, bold
- A thin shrinking timer bar underneath shows the 4-second window
- Auto-dismisses after 4 seconds
- Tap anywhere on the toast to restore the deleted item

---

## 9. Bottom Navigation Bar

- 3 tabs: **Shopping List** (primary) · **Categories** · **Settings**
- Active tab: deep green icon + deep green label
- Inactive tabs: grey icon + grey label
- Sharp geometry, no rounded tab indicator

---

## 10. Empty State (Shopping List)

When the list has no active items:

- Large bold typographic message in deep green display weight: **"Nothing to grab."**
- Thin electric yellow underline beneath the full stop
- No illustration, no secondary message
- The inline Add Item bar remains visible at the bottom

---

## 11. Interaction Summary

| Gesture | Result |
|---|---|
| Tap item | Strikethrough (thin green line, grey text) — item stays |
| Tap struckthrough item | Restores item to active state |
| Swipe item | Item disappears; undo toast appears |
| Tap undo toast | Restores deleted item |
| Type in bottom bar + send | Adds item; AI assigns category |

---

## 12. Design Principles

1. **Speed over beauty** — every tap, swipe, and read must be faster than the last app the user tried
2. **One-handed first** — primary actions reachable from the bottom third of the screen
3. **High contrast always** — the app is used under harsh fluorescent store lighting
4. **No clutter** — collected items fade, deleted items disappear, empty states say one thing