# Quickstart: Validating List Sharing End-to-End

Manual validation using two Android emulators (or one emulator + one physical device) against a locally-run `FoodManager.Api`, following this repo's existing `deploy/run.ps1`/`deploy/deploy-flutter.ps1` workflow.

## Setup

1. Start `FoodManager.Api` locally (`dotnet run` from `src/FoodManager.Api`, or however it's normally run in dev).
2. Boot two Android emulator instances (or use `FoodManager_API35` plus a second AVD), each running its own install of the Flutter app pointed at the same `apiBaseUrl` (`lib/services/api_config.dart`).

## Story 1 — Generate an invite (P1)

1. On Device A, with a fresh local-only list (a few default items visible, no prior sharing), trigger "Share list" / generate invite.
2. **Expect**: a 5-digit invite code is shown within ~30s (SC-001), no link/URL; Device A's list is now server-authoritative (subsequent app restarts still show the same content, now sourced via the household rather than only the seeded local copy).
3. Re-trigger invite generation on Device A a second time. **Expect**: a new 5-digit code is issued, but no second household is created (verify via API/db inspection if needed) — Acceptance Scenario 1.2.

## Story 2 — Join via invite (P2)

1. On Device B (a separate install, with its own different local-only list/items), manually enter Device A's 5-digit invite code.
2. **Expect**: a confirmation prompt warns that Device B's current list will be replaced (research.md §6) before proceeding.
3. Confirm. **Expect**: within ~10s (SC-002), Device B shows Device A's household list contents, not a merge of the two.
4. Attempt to join again using the same (now-redeemed) code from a third device/install. **Expect**: rejected as "already used," distinct from an unrecognized-code message (Acceptance Scenario 2.4).
5. Generate a fresh invite, wait over 1 hour (or adjust `ExpiresAt` in test data), attempt to redeem it. **Expect**: rejected as "expired."

## Story 3 — Real-time sync (P3)

1. With Device A and Device B both online and joined to the same household, add an item on Device A.
2. **Expect**: the item appears on Device B within a few seconds, no manual refresh (SC-003).
3. Edit, purchase (strike through), and delete an item on Device B; verify each change appears on Device A within a few seconds.
4. On a third device/install *not* part of this household, verify none of the above changes ever appear.

## Story 4 — Offline outbox flush (P4)

1. On Device B, disable network (airplane mode).
2. Add/edit/delete several items. **Expect**: no errors, the UI behaves exactly as it does for a local-only list.
3. Re-enable network. **Expect**: within 30s (SC-004), all queued mutations reach the server and appear on Device A.

## Story 5 — Conflict resolution (P5)

1. Put both Device A and Device B in airplane mode.
2. On both devices, edit the *same* item (e.g. change its quantity to different values) while both are offline.
3. Reconnect Device A first, then Device B a few seconds later.
4. **Expect**: once both flushes complete, both devices converge on the later of the two edits (by server-receipt order, research.md §5) — verify by checking which value is shown on both devices; no crash, no duplicate item, no conflict prompt on either device (SC-006).
5. Repeat with a delete-vs-edit pair instead: while both offline, delete an item on Device A and edit that *same* item on Device B. Reconnect Device A first, then Device B. **Expect**: whichever change reaches the server later wins — if the edit (Device B) flushes later, the item reappears on both devices with Device B's edited fields; if the delete (Device A) flushes later, the item stays deleted on both devices. Either outcome is correct as long as both devices converge on the same one, with no crash and no conflict prompt (FR-011, research.md §10).

## Regression check (FR-006)

With a *third*, never-shared install, use the app normally (add/edit/delete/purchase items) with network fully disabled at the OS level for the whole session. **Expect**: full functionality, no error indicators, and (if inspectable) zero attempted network calls — confirming sharing one list has no effect on a device that never shares.
