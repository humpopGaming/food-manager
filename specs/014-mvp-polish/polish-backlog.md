---
description: "Priority-ordered index of MVP polish items — the master list so nothing gets lost"
---

# MVP Polish Backlog — Priority-Ordered Index

**Created**: 2026-09-09

**Status**: Draft — awaiting `/speckit.plan`

**Purpose**: The single place every "tiny detail that makes the app feel finished" is
recorded, ranked, and given a spec. Full requirements and acceptance criteria for each
item live in [spec.md](spec.md) under the matching **P#** user story. This file is the
at-a-glance checklist; spec.md is the contract.

Scope boundary: this feature is **craft and perceived quality only**. No new user-facing
capability, no data-model change, no server change. If an item needs backend work it is
out of scope and called out as such.

---

## P1 — Ship before testers are invited

These are the difference between "a build" and "an app". Every one is on a path a tester
hits in the first 60 seconds.

| #  | Item | One-line intent | Current state |
|----|------|-----------------|---------------|
| P1-1 | **Add-item loop** | Keyboard stays up, focus returns to the field, whitespace trimmed, duplicates nudged not silently doubled, item appears instantly | Partial — add bar exists; keyboard/focus/dup behaviour unverified |
| P1-2 | **Undo for every destructive action** | Delete item, delete category, clear checked, delete list all offer a reachable undo that survives navigation | Partial — toast component + some undo exist; coverage not audited |
| P1-3 | **Haptics on the moments that matter** | One light tap on add / strike-through / delete / reorder-drop, consistent everywhere, respects system setting | Partial — `HapticFeedback` used in 4 files; not consistent or complete |
| P1-4 | **Optimistic UI + categorisation transition** | Item shows the instant you hit enter; category fills in with a subtle animated move, never a blocking spinner | Partial — animations present; categorisation-settle transition unverified |
| P1-5 | **Crash & error reporting** | A tester's "it crashed" is actionable — stack trace, build, device captured automatically | **Missing** — no Crashlytics; Firebase core already present |
| P1-6 | **In-app feedback channel** | "Send feedback" in Settings opens a pre-filled email with app version + device + Android version in the body | **Missing** — no `url_launcher`, no feedback entry point |

## P2 — Visible craft, ship in the testing window

Testers will notice these within the first session and they shape the "does this look
professional" verdict.

| #  | Item | One-line intent | Current state |
|----|------|-----------------|---------------|
| P2-1 | **Spacing scale audit** | Every screen's padding/gaps snap to the 4/8/12/16 token scale; no off-grid values | Tokens exist (`design/tokens/spacing.dart`); adherence not audited |
| P2-2 | **One accent colour, used consistently** | The primary action on every screen uses the same accent treatment; secondary actions never compete | Theme exists; cross-screen consistency not audited |
| P2-3 | **Empty & error states** | First-launch teaches (not a blank screen); empty-list vs empty-category say which; local shopping-list path never shows a network error | Empty-state widgets exist; first-run teaching + copy pass needed |
| P2-4 | **System font scale + full dark mode** | Nothing clips or overflows at 200% text size; every screen is correct in dark mode | `darkTheme` wired; no text-scale handling or test seen |
| P2-5 | **App icon & splash screen** | Launcher icon and splash are real branding, not the Flutter default or the checklist placeholder | Placeholder icon in place (per `pubspec.yaml` note); splash unverified |
| P2-6 | **Build/version visible in Settings** | A tester can read the exact version+build they're on without leaving the app | `package_info_plus` present; surfaced state unverified |

## P3 — Continuity & depth, ship before production promotion

Felt, rarely articulated. They make the app feel like it respects the user's time.

| #  | Item | One-line intent | Current state |
|----|------|-----------------|---------------|
| P3-1 | **State restoration** | Returning to the app restores selected tab, scroll position, and any half-typed item; survives process death | Only `reorderable_row_list` touches scroll; no `RestorationMixin` |
| P3-2 | **Predictable back / gesture nav** | Back from a sub-screen never exits the app unexpectedly; system back and gesture nav behave the same as the in-app back affordance | Fixed 3-tab `IndexedStack`; back behaviour not audited |
| P3-3 | **Just-in-time permissions & prompts** | Nothing asks for an account, permission, or consent until the moment it's actually needed | Alexa flow already does this; app-wide audit needed |
| P3-4 | **Reorder & motion feel** | Drag lift / shadow / drop, list insert/remove, and section transitions use one consistent, quick (150–250ms) motion language | `ReorderableRowList` exists; timing/curve consistency not audited |
| P3-5 | **Async > 300ms shows a calm loading state** | Model load, sync, sign-in show a non-janky skeleton or inline progress, never a frozen frame or a full-screen spinner where an inline one would do | Model-load fallback exists; broader audit needed |

---

## How this gets executed

1. `/speckit.plan` against [spec.md](spec.md) → `plan.md` + design notes.
2. `/speckit.tasks` → `tasks.md`, tasks grouped by the P# stories, test-first.
3. Build P1 as one increment; run `flutter test` + the emulator `integration_test/`
   suites named in each story's acceptance criteria.
4. Cut an internal-track AAB, invite testers, then land P2 / P3 as follow-on increments.

Each P# is independently shippable — none blocks another — so the priority order is the
recommended sequence, not a dependency chain.
