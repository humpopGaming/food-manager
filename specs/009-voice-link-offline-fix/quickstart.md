# Quickstart: Verifying the Voice-Link Offline Fix

Manual verification on the `FoodManager_API35` Android emulator (or a device), in addition to the widget tests in Phase 2.

## Prerequisites

- Signed into a Google account in the app (voice-link status is only fetched while signed in).
- At least one shopping list with `householdId` set (create a list, then share it via "Generate invite" so it gets a household; or use a previously voice-linked list).

## Scenario 1 — Opening a shared list offline (User Story 1)

1. Enable Android airplane mode (or otherwise cut network access) on the emulator/device.
2. From Lists Home, tap into the shared/voice-linked list.
3. **Expect**: categories and items appear immediately — no indefinite spinner over the whole screen.
4. **Expect**: a small spinner appears briefly in the AppBar actions area, then is replaced by a small, subtle status icon (not a full-screen error).
5. Tap the status icon.
6. **Expect**: a dialog appears with a plain-language connection-error explanation and "OK"/"Retry" buttons.
7. Tap "OK". **Expect**: dialog closes, icon disappears.
8. Reopen the failure state (revisit the list, or trigger another failed fetch), open the dialog again, and dismiss it via the Android back button.
9. **Expect**: same result as "OK" — dialog closes, icon disappears (Clarification 1).
10. Trigger the failure state again, open the dialog, tap "Retry".
11. **Expect**: dialog closes, spinner reappears, then (still offline) reverts to the failure icon again.
12. Re-enable network, tap the icon, tap "Retry".
13. **Expect**: spinner appears then disappears with no lingering confirmation (FR-004).
14. While in any of the above states, add an item, check off an item, and delete an item.
15. **Expect**: all succeed normally — the voice-link failure never blocks list interaction (SC-002).

## Scenario 2 — Opening the list's ⋮ action menu offline (User Story 2)

1. With airplane mode still enabled, go to Lists Home and tap ⋮ on the shared/voice-linked list.
2. **Expect**: the action sheet opens promptly (no hang) (SC-004).
3. **Expect**: the "Set as Alexa voice list" / "Unlink Alexa voice list" row shows a small trailing status icon instead of its normal state.
4. Tap that row (or its icon).
5. **Expect**: the same failure dialog from Scenario 1 appears instead of the designate/unlink action running.
6. Tap Rename, Duplicate, Delete, or Share (as applicable) from the same open sheet.
7. **Expect**: each proceeds normally, unaffected by the voice-link failure.

## Scenario 3 — Settings page (regression check, User Story 3)

1. With airplane mode enabled and signed in, open Settings.
2. **Expect**: a friendly snackbar/error message appears; the rest of the page (including anything not related to voice-link) remains usable. No change in behavior from before this feature.

## Scenario 4 — Unaffected local-only list (regression check)

1. With airplane mode enabled, open a list that has never been shared or voice-linked.
2. **Expect**: loads immediately with no spinner or icon of any kind in the AppBar — this path makes no network call at all (FR-011).
