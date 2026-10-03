# Bug: Account icon button in My Lists header does nothing

Issue #42, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

## Problem
The circular icon button in the top-right of the My Lists header (next to the `⋮` context-menu button) is unresponsive — tapping it has no effect. Confirmed on the `FoodManager_API35` emulator: before/after screenshots of the tap are pixel-identical, no sheet/page/dialog opens.

Per the bug report: "logged in I would expect it to show the users icon" — i.e. the button should at minimum be functional, and ideally reflect/lead to the signed-in user's identity.

## Where
`src/FoodManager.Flutter/lib/pages/lists_home_page.dart`, `_header()` method, lines 584-589:

```dart
Container(
  width: 32,
  height: 32,
  decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
  child: Icon(Icons.person, size: 18, color: colors.onPrimary),
),
```

This is a plain `Container` — no `GestureDetector`/`InkWell`/`onTap` wired up at all, so it's non-interactive by construction, not just visually broken.

## Expected
Tapping the button should do *something* meaningful — e.g. open account/profile info, or at minimum route to `SettingsPage` (already reachable via `onOpenSettings` callback threaded through this page) until a dedicated account screen exists. Needs a product decision on exact destination, but "does nothing" is not acceptable per the ticket.

## Repro
1. `flutter run --flavor dev` against `FoodManager_API35` emulator.
2. On My Lists, tap the circular person-icon button top-right of the header.
3. Nothing happens.

Source: Notion "Work items" board, Bugs card (in-progress).

## Triage findings
<!-- bug-triage:findings -->
## Triage: Account icon button in My Lists header does nothing

**Confirmed:** code-read only (also visually confirmed on the `FoodManager_API35` emulator in
the session that filed this issue — before/after tap screenshots were pixel-identical).

### Root cause
`src/FoodManager.Flutter/lib/pages/lists_home_page.dart:584-589`, inside `_header()`:

```dart
Container(
  width: 32,
  height: 32,
  decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
  child: Icon(Icons.person, size: 18, color: colors.onPrimary),
),
```

This is a plain `Container` — no `GestureDetector`/`InkWell`/`onTap` wired up at all. It is
non-interactive by construction, not just visually broken.

### Repro
1. `flutter run --flavor dev` against the `FoodManager_API35` emulator.
2. On My Lists, tap the circular person-icon button top-right of the header.
3. Nothing happens — no sheet, page, or dialog opens.

### Suggested fix direction
Wrap the `Container` in a `Material` + `InkWell` (matching the tap-affordance pattern already
used elsewhere on this page, e.g. `_contextMenuButton`) and give it an `onTap`. Destination is
a product call, not specified by the ticket — the lowest-risk option that satisfies "does
something meaningful" without inventing a new account screen is routing to the existing
`SettingsPage` via the `onOpenSettings` callback already threaded through `ListsHomePage`
(see `RootShellPage._openSettingsTab`) until a dedicated account/profile screen exists.

### Open questions for the maintainer
Whether the button should open Settings (reusing the existing callback, lowest risk) or a new
dedicated account/profile screen. Recommend Settings for this fix — a new screen is a
feature, not a bug fix, and the ticket's own wording ("logged in I would expect it to show the
users icon") reads as wanting *something* here now, not necessarily a new screen immediately.
