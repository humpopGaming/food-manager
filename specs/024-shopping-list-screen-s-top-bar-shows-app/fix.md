# Bug: Shopping list screen's top bar shows app branding instead of the active list's name

Issue #55, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

**Describe the bug**
On the shopping list screen (`ShoppingListPage`), the top app bar shows the app's own branding/title instead of the name of the shopping list currently open.

**Expected behavior**
The top bar should show the active list's name, so the user can tell which list they're viewing, especially once there is more than one list.

**Why this matters**
With multiple lists now supported (list badges, letter colours, etc. recently added), showing generic app branding instead of the list name makes it ambiguous which list is open.

**Scope**
Client-only (Flutter), `ShoppingListPage` top bar / `AppBar` title.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Shopping list top bar shows app branding instead of the active list's name

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/pages/shopping_list_page.dart:1154` — `_brandedTitle()` renders a
literal, hardcoded string `'My Lists'` as the AppBar title (alongside a `'FOOD MANAGER'`
eyebrow line from `FmAppMark`), regardless of which list is open. The surrounding comment
(lines 1122-1132) documents this as a deliberate nav-model decision from 2026-09-15
(STITCH-HANDOVER.md §2.1): at that time this page had a single implicit list, so "My Lists"//
app branding stood in for a list name. Multi-list support (badges, letter colours — see
`71806d4`/`4c8e922`) has since made that stale: a user with more than one list now sees the
same "My Lists" branding regardless of which list is open, with no way to tell from the app
bar alone.

The fix is straightforward because the data is already available and already used elsewhere
on this same page: `widget.list.name` (`ShoppingList.name`, `models/shopping_list.dart:6`) is
referenced at lines 313, 329, 344, 368, 469 and 706 of this file for exactly this list's
display name (dialogs, voice-list toasts, etc.) — `_brandedTitle` is the one place on the page
that doesn't use it.

### Repro
1. Open the app with two or more shopping lists created.
2. From Lists Home, open any list other than the first.
3. Observed: the top bar shows the "FOOD MANAGER" eyebrow + "My Lists" title (identical for
   every list). Expected: the title reflects the open list's actual name (e.g. "Lidl Run").

### Suggested fix direction
Replace the hardcoded `'My Lists'` `Text` (line 1153-1161) with `widget.list.name` (apply the
same `maxLines: 1` / `TextOverflow.ellipsis` treatment already in place, since list names can
be long). Whether the "FOOD MANAGER" eyebrow line / `FmAppMark` logo stay as-is above the list
name, or should also change, is a visual-hierarchy call — no visual regression test exists
for this AppBar today, so verification is widget-test coverage asserting the title text
reflects `widget.list.name` (not a literal screenshot diff).

### Open questions for the maintainer
None — this is a clear-cut fix. (One minor note: keeping "FOOD MANAGER"/logo in place above
the list name is assumed correct since the bug report only objects to the title line, not the
branding eyebrow — flag if that assumption is wrong.)
