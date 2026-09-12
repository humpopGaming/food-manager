# Quickstart: Verifying Sharing Completion

## Automated (must pass before PR)

```powershell
dotnet test FoodManager.slnx
flutter test
```

Then, per the Definition of Done (this touches the sync/sharing path), run the sync
`integration_test/` suites on the `FoodManager_API35` emulator:

```powershell
./deploy/run.ps1
# then, from src/FoodManager.Flutter:
flutter test integration_test/ -d emulator-5554
```

## Manual verification (two-device flow — mirrors spec.md's Independent Tests)

1. **Share from the list itself (US1)**: On device A, open an owned list → AppBar overflow
   menu → confirm "Share list" is present, opens the existing invite sheet, and shows the
   `Icons.ios_share` icon (not the old node-graph glyph). Join the list from device B via
   the generated code, then reopen the overflow menu as device B (non-owner) → confirm
   "Share list" is absent.

2. **Collaborators (US2)**:
   - On device A (owner), after B joins: confirm the collaborators (people) icon now shows
     on both the shopping-list AppBar and the Lists Home row for that list.
   - Tap it → sheet lists A tagged "Owner" and B by Label with a joined date, both as muted
     text where specified.
   - Remove B from A's sheet → on B's device, next sync silently drops the list from Lists
     Home (no toast).
   - Re-share, re-join from B, then on B use "Leave list" → same silent result on B; A's
     collaborators icon disappears from both surfaces since B was the only other member.
   - As A (sole member again), attempt "Leave list" → blocked with the "delete the list
     instead" message.
   - As B (rejoin), attempt a direct `POST /households/invites` call with B's deviceId →
     confirm `403`.

3. **Invite TTL (US3)** — cannot be fully verified in an automated run (DynamoDB TTL sweep
   latency, see `contracts/invite-ttl.md`). Manual spot-check against a **dev** AWS
   environment only:
   - Generate an invite, don't redeem it. Inspect the item in the DynamoDB console/CLI,
     confirm `ExpiresAtEpoch` is set and matches `ExpiresAt`.
   - Redeem a different invite. Confirm `ExpiresAtEpoch` updates to ~7 days out and
     redeeming the same code again returns the existing "already used" error before that
     window passes.
   - Do not attempt to wait out the real TTL sweep as part of this checklist — that's an AWS
     background process on the order of hours, not something to gate a PR on.

## Offline check (FR-011)

With the emulator's network disabled (or `ConnectivityService`'s probe stubbed offline in a
widget test): open the collaborators sheet for a previously-loaded shared list → confirm it
renders the last-known members from cache with a quiet offline indicator, and that
tapping "Remove"/"Leave" surfaces a "needs connection" state rather than hanging or
throwing.
