# Spec 036: Shared lists after a restore, and visible sync problems

Status: draft, 2026-12-28. Nothing implemented.

## Problem

- A reinstall or phone move restores Shopping Lists from the Android backup without saying so.
- The backup includes unsent changes (`outbox.json`), so old changes can be sent again.
- A shared list can stop syncing with no message. A tester phone does this when Play switches it
  between the dev and prod builds, which use different servers.
- The members panel compares a member id with the device id, so it no longer recognises your own row
  (since `ea5dfc2`, not in the 1611 release).
- The owner row has no name, the same person can appear twice, and a list counts as "Shared" when the
  only other member is your own account.

## User stories

1. **Restore notice (P2).** After a restore, I am told which lists came back. There is one button, OK.
   There is no option to delete or decline them.
2. **No replayed changes (P2).** A restore never sends changes queued before the backup.
3. **Sync problems are visible (P1 for rejection, P2 for a missing list).** When a shared list cannot
   sync for a reason that waiting will not fix, the list says so and says what to do.
4. **Right actions on the members panel (P1).** I can Leave a list I joined, and remove others from a
   list I own, never myself.
5. **Honest names (P3).** My row says "You", I appear once, the owner row is never blank, and "Shared"
   means another person is on the list.

P1 must ship before the next Promote to Prod.

## Requirements

- **FR-001** Actions on the members panel and share sheet MUST use the server's `isYou`, falling back
  to the device id only for cached entries that predate it.
- **FR-002** A 401 on a shared-list call MUST show on that list that this phone is no longer
  recognised, and offer the way back (FR-003). It MUST NOT be shown as "offline".
- **FR-003** The way back: the phone takes a new identity. A joined list needs a new invite from its
  owner. An owned list can be shared again, and its members need new invites. The app MUST say this
  before acting, and MUST NOT delete any Item.
- **FR-004** A 404 MUST show that the list is no longer on the server. Sharing it again (invite or
  Alexa) MUST ask first, because it makes a new copy owned by this phone.
- **FR-005** A 403 MUST tell the user the list was removed, not drop it silently.
- **FR-006** On the first launch after a restore, show the restored list names once. The sign-in line
  appears only when signed out. An app update MUST NOT show the notice.
- **FR-007** `outbox.json` MUST be excluded from cloud backup and device transfer.
- **FR-008** On a detected restore, queued list changes MUST be discarded before the first send.
- **FR-009** After a restore, a shared list MUST fetch the server copy before it can be edited, when a
  connection exists. Offline, show the restored copy and fetch on reconnect.
- **FR-010** A list is "Shared" only when a member other than you is on it. When that is unknown
  (never fetched), keep the current behaviour.
- **FR-011** All of the above MUST work with a slow or missing connection (constitution).

## Accepted losses

- A change made offline and never sent before an uninstall or phone move is not carried over.
- Unsent error reports in the same outbox file are not carried over.

## Out of scope

- Deleting or declining restored lists.
- Recovering a rejected phone identity without a new invite (would need proof of ownership by
  account; revisit if FR-002 is reported in practice).
- Separating dev and prod apps. Testers use a separate account or phone for dev builds.

## Success criteria

- Restoring an old backup sends nothing that was queued in it.
- Every non-connectivity sync failure on a shared list produces something the user can see.
- No members panel offers you Remove on yourself, or hides Leave from a joined member.
