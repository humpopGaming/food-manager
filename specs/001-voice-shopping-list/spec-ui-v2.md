# UI Specification v2 — Shopping List, Categories & Settings

**Created**: 2026-06-23
**Status**: Active

## Shopping List Page

### Layout
- No navigation bar / title.
- Three-tab bar at bottom: Shopping List, Categories, Settings. Active tab is highlighted and underlined.

### Add Item
- An "Add Item" bordered button (rounded rectangle, primary colour border and text) sits above the tab bar.
- Tapping it transforms the button into a full-width `Entry` in the same position.
- User types item name and presses Return → item is added, field reverts to button.
- Tapping away (unfocus) without pressing Return → input is discarded, field reverts to button.
- On add, the mock AI categorisation service assigns the item to the best matching category. Items with no match go to Uncategorized.

### Item rows
- No checkbox.
- Item name displayed under its category header.
- Single tap toggles a **red strikethrough** on the item name (default; configurable in Settings → Cross Off Items).
- Swipe left → **Delete** (red action).
- Swipe right → **Collected** (green action). Sets `IsPurchased = true`. Stored persistently.
- Right-side icon is a **pencil (✏)** that navigates to the Add/Edit detail page.

### Category headers
- Shown as bold labels with primary-colour background.
- Empty categories are hidden.

---

## Categories Page

### Layout
- No navigation bar / title.
- Same "Add Category" bordered button at the bottom, same inline-expand behaviour as Shopping List.

### Category rows
Each row has:
- Left: drag handle icon (⠿) indicating draggability.
- Centre: category name (or inline `Entry` when editing).
- Right: pencil edit icon (✏) — tapping starts inline edit; user edits name and presses Return to commit.
- Far right: ✕ delete button (red) for all categories except **Uncategorized**.
- **Uncategorized** shows a greyed-out dash (–) instead of ✕, making it clear it cannot be deleted without using a lock symbol.

### Delete behaviour
- If a category has items, show a warning: "'{name}' has N item(s). They will move to Uncategorized. Delete anyway?"
- On confirm, items in the deleted category are reassigned to Uncategorized and the category is removed.

### Drag-to-reorder
- Drag handles are always visible to signal draggability.
- Dragging a row gives visual feedback (elevation/shadow lift) and haptic feedback.
- On drop, the new order is persisted.

---

## Settings Page

### Layout
- No navigation bar / title.
- Rows grouped into sections: **Account**, **Display**, **Behaviour**.
- Each row shows the setting name on the left and the current value + chevron on the right.
- Tapping a row (where applicable) navigates to a dedicated sub-page.

### Account section
- **Signed in as** — shows the email address from `Preferences["account_email"]`.

### Display section
- **Theme** → sub-page: System / Light / Dark (radio list, checkmark on selected).
- **Portrait Orientation Lock** → inline Toggle switch (no sub-page).

### Behaviour section
- **Cross Off Items** → sub-page: Single tap / Double tap.
  - Single tap (default): one tap toggles strikethrough.
  - Double tap: requires two taps to toggle.
- **Quantity Units** → sub-page: Metric / Imperial.
- **First Day of Week** → sub-page: Monday–Sunday radio list.

### Sub-pages
- Standard Android back button at top left.
- Title = setting name.
- Short description line where helpful.
- Options displayed as a list with a checkmark (✓) on the currently selected option.
- Selecting an option saves immediately and navigates back.

---

## Out of scope for this iteration
- Haptic feedback implementation (Android `Vibrator` API) — drag handle is visual-only for now.
- Real AI categorisation — `MockAiCategorizationService` remains.
- Real auth — account email read from `Preferences`.
- Portrait lock enforcement (`DeviceDisplay.KeepScreenOn` / orientation lock) — preference stored but not enforced yet.
