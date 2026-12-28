# Plan 036

## Depends on

PR #150 (spec 034) changes `household_sync_service.dart`, `membership_service.dart`,
`household_repository.dart` and `HouseholdsController.cs`. Merge it first, then rebase this branch.

## Delivery: three PRs, in order

| PR | Contents | Server change |
|---|---|---|
| A | Members panel (FR-001), rejected phone (FR-002, FR-003) | No |
| B | Restore notice and outbox (FR-006 to FR-009) | No |
| C | 404/403 messages (FR-004, FR-005), names and "Shared" (FR-010) | Yes |

Each bumps the patch version once.

## Design

**Members panel.** Pass `isYou` into `FmCollaboratorPerson` and the share sheet. Callers:
`lists_home_page.dart`, `shopping_list_page.dart`. No server change.

**Sync state.** `HouseholdSyncService.reconcile` returns an outcome (`ok`, `offline`, `rejected` 401,
`missing` 404, `removed` 403) in place of a bool. The list page shows a banner for `rejected` and
`missing`. State is held per list in memory and recomputed on the next sync.

**New identity.** `HouseholdRepository` replaces `deviceId` and `deviceSecret`, drops queued changes,
and detaches every shared list locally (Items kept). This affects all shared lists on the phone, which
the confirmation must say. The server is unchanged: its trust-on-first-use rule stays.

**Restore detection.** A marker file `app_flutter/install_marker.json`, excluded from backup. A restore
is: no marker, `lists.json` already present, and `installTime == updateTime` (`package_info_plus`).
The last check stops existing users seeing the notice on the first update that ships the marker.
Run it in `main()` before anything writes to the documents folder or calls `flush()`.

**Outbox.** Add `outbox.json` to both sections of `data_extraction_rules.xml`, and also clear queued
list changes on a detected restore (backups taken before this change still hold the file).

**Fetch before edit.** A restored shared list is marked "not yet fetched". Its page holds editing
until the first fetch succeeds or the phone is known to be offline.

**Names and "Shared" (server).** Add an optional `LinkedDeviceId` to account memberships, set when a
verified device creates one or fetches members with its session token. `GET .../members` merges an
account row into its linked device row and marks both as `isYou` for the caller. Older app builds see
fewer rows and need no change. Rows never linked stay as they are.

## Risks

- A restore where the app auto-updates before its first launch is not detected. Accepted: FR-007
  still keeps the outbox out.
- A new identity (FR-003) cannot be undone. It needs a clear confirmation.
- Whether Android applies the new exclude rule to older backups is unverified, hence the discard step.

## Testing

Test-first. `flutter test`, `dotnet test FoodManager.slnx`, and the `household_sync_test` device suite
(Definition of done: this touches sync). Restore behaviour also needs a manual `adb shell bmgr`
backup and restore on the emulator.
