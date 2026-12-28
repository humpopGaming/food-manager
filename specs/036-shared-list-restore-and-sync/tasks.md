# Tasks 036

Tests first in each group. Start after PR #150 is merged and this branch is rebased.

## PR A (before the next Promote to Prod)

- [ ] T001 Failing widget tests: joined member gets Leave, owner gets no Remove on own row, with
      random member ids; old cache entries still work.
- [ ] T002 Use `isYou` in the collaborators sheet, share sheet and both pages.
- [ ] T003 Failing tests: 401 gives a `rejected` outcome, offline does not.
- [ ] T004 `reconcile` returns an outcome; banner on the list page.
- [ ] T005 Failing tests: new identity keeps all Items, detaches shared lists, drops queued changes.
- [ ] T006 Confirmation and new-identity action.
- [ ] T007 Run `household_sync_test`; version bump; PR.

## PR B

- [ ] T010 Failing tests for restore detection: restore, fresh install, app update, first rollout.
- [ ] T011 Install marker and detection, run before any write or send.
- [ ] T012 Exclude `outbox.json` and the marker in `data_extraction_rules.xml`.
- [ ] T013 Failing test: an old queued add is not sent after a restore. Then discard on restore.
- [ ] T014 Restore notice (one OK button; sign-in line only when signed out).
- [ ] T015 Fetch before edit on restored shared lists, with the offline path.
- [ ] T016 Emulator backup and restore with `bmgr`; device suites; version bump; PR.

## PR C

- [ ] T020 Failing tests: 404 and 403 messages; confirm before sharing a missing list again.
- [ ] T021 Messages and confirmation.
- [ ] T022 Failing API tests: linked account row merged, `isYou` set, unlinked rows unchanged.
- [ ] T023 `LinkedDeviceId` in both membership stores and `GET .../members`.
- [ ] T024 "You" and owner names; "Shared" badge and filter from members.
- [ ] T025 Update `contracts/members.md`; dotnet and device suites; version bump; PR.
