# Feature Specification: Sharing Completion

**Feature Branch**: `016-sharing-completion`

**Created**: 2026-09-10

**Status**: Draft

**Input**: User description (grilling 2026-09-10, workstream B): "Finish list sharing.
(2) Add a 'Share list' entry to the shopping-list context menu (owner-only). (5) The
collaborators view is a stub ('Collaborators view is not built yet') — wire the existing
`FmCollaboratorsSheet` to real data showing who a list is shared with, let the owner
remove a collaborator and any member leave a list they joined; hide the collaborators
icon when the list isn't shared with anyone. (6) Replace the misleading share affordance
icon with a proper share icon. (7) Dead single-use invite codes accumulate in DynamoDB —
clean them up with native TTL, no scheduled job."

Full decision rationale: [../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md)
§"016".

## Clarifications

### Session 2026-09-10

- Q: What identifies a collaborator in the sheet? → A: The owner-assigned **Label** only
  (no email/name available server-side). Owner row tagged "Owner"; `joinedAt` as muted
  text.
- Q: Who can remove collaborators? → A: Owner-only removes others. Any member can remove
  themselves (leave a list they joined). Owner cannot leave while other members exist.
- Q: What does a removed/left device see? → A: Silent — the shared list is just removed
  from their Lists Home. No toast.
- Q: Can a non-owner member generate an invite? → A: No. Sharing is owner-only; the
  server must now enforce this.
- Q: When is the collaborators icon shown? → A: Only when the list has ≥ 1 member besides
  the owner. On both the shopping-list AppBar and the Lists Home list row.
- Q: Invite-code cleanup mechanism? → A: DynamoDB native TTL (`ExpiresAtEpoch`), matching
  the existing `AuthorizationCode` pattern. No scheduled Lambda. Codes are single-use.

## User Scenarios & Testing *(mandatory)*

### User Story 1 — Share a list from the list itself (Priority: P1)

The owner of a list can start sharing it from the list's own screen, not only from Lists
Home.

**Independent Test**: Open a list you own → AppBar overflow menu → "Share list" → the
invite flow opens. Repeat as a non-owner member → no "Share list" entry.

**Acceptance Scenarios**:

1. **Given** the user owns the open list, **When** they open the AppBar overflow menu,
   **Then** a "Share list" entry is present and opens the existing invite sheet.
2. **Given** the user is a member but not the owner, **When** they open the menu, **Then**
   there is no "Share list" entry.
3. **Given** the Lists Home actions sheet, **When** viewed, **Then** its existing "Share
   list" entry is unchanged (still owner-only).

---

### User Story 2 — See and manage who a list is shared with (Priority: P1)

Anyone on a shared list can see who else is on it. The owner can remove people; any member
can leave.

**Independent Test**: Share a list, have a second device join. On the owner device, the
collaborators icon now appears (AppBar + Lists Home row). Tap it → sheet lists the owner
("Owner" tag) and the joiner (Label, joined date). Remove the joiner → their device no
longer has the list. Re-join, then on the joiner device use "Leave list" → same result.

**Acceptance Scenarios**:

1. **Given** a list shared with ≥ 1 other member, **When** any member views the
   shopping-list AppBar or the Lists Home row for that list, **Then** a collaborators
   (people) icon is shown.
2. **Given** a list not shared with anyone, **When** viewed, **Then** no collaborators
   icon is shown anywhere.
3. **Given** the collaborators sheet is open, **When** it renders, **Then** it lists every
   member by Label, tags the owner row "Owner", and shows each member's joined date as
   muted text.
4. **Given** the owner has the sheet open, **When** they remove a non-owner member,
   **Then** that membership is deleted server-side and the member's device loses access on
   its next sync.
5. **Given** a non-owner member has the sheet open, **When** they choose "Leave list",
   **Then** their own membership is deleted and the list is removed from their Lists Home.
6. **Given** the owner is the only member left besides zero others, **When** they attempt
   to leave, **Then** it is blocked with a message directing them to delete the list
   instead.
7. **Given** a member's access was removed, **When** their app next syncs, **Then** the
   shared list is silently removed from their Lists Home (no toast, no error).
8. **Given** a non-owner member, **When** they look for a way to invite others, **Then**
   there is none, and a direct API call to generate an invite as a non-owner is rejected.

---

### User Story 3 — Dead invite codes clean themselves up (Priority: P2)

Single-use invite codes do not accumulate indefinitely in the database.

**Independent Test**: Generate an invite, do not redeem it, advance past its `ExpiresAt` →
the row is gone from DynamoDB within the TTL window. Generate another, redeem it → the row
persists ~7 days then is gone.

**Acceptance Scenarios**:

1. **Given** an unredeemed invite past its `ExpiresAt`, **When** the DynamoDB TTL sweep
   runs, **Then** the invite item is deleted.
2. **Given** a redeemed invite, **When** ~7 days have passed since redemption, **Then** it
   is deleted; before then, redeeming the same code still returns a clear "already used"
   error.
3. **Given** the TTL attribute, **When** an invite is created or redeemed, **Then**
   `ExpiresAtEpoch` is set correctly (= `ExpiresAt` unredeemed, = `redeemedAt + 7d`
   redeemed).

---

### Edge Cases

- Owner removes a member who is currently editing the list → member's next write 403s and
  the list disappears; the pre-existing "list deleted remotely" handling
  (`shopping_list_page.dart:~133`) covers the open-page case.
- Two owners? Not possible — one `OwnerDeviceId` per household.
- Collaborators sheet opened while offline → shows last-known members with a quiet
  offline indicator; remove/leave actions queue or show "needs connection" per the
  constitution's graceful-degradation rule.
- Invite generated, list then deleted before redemption → redeeming returns "not found"
  (household gone); the invite row TTLs out.
- Member leaves, then is re-invited → new membership, new Label as the owner sets it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The shopping-list AppBar overflow menu MUST include a "Share list" action
  for the list owner only; it opens the existing invite sheet.
- **FR-002**: `GET /households/{householdId}/members` MUST return the household's members
  as `[{deviceId, label, isOwner, joinedAt}]` for any authenticated member of that
  household.
- **FR-003**: The collaborators sheet MUST display members by Label, tag the owner, and
  show joined dates; it MUST NOT display email or any identifier the server does not hold.
- **FR-004**: `DELETE /households/{householdId}/members/{deviceId}` MUST delete the named
  membership when the caller is the household owner (any target) or when the caller is the
  target (self-leave).
- **FR-005**: The owner MUST NOT be able to remove themselves while other members exist;
  the API MUST reject it and the UI MUST not offer it.
- **FR-006**: A device whose membership has been deleted MUST silently lose the shared
  list from its Lists Home on next sync — no toast, no error surface.
- **FR-007**: `POST /households/invites` MUST reject generation by a non-owner of the
  target household.
- **FR-008**: The collaborators (people) icon MUST be shown on both the shopping-list
  AppBar and the Lists Home row for a list, and ONLY when that list has ≥ 1 member
  besides the owner.
- **FR-009**: The share affordance MUST use a recognisable share icon
  (`Icons.ios_share` / `Icons.share`), replacing the current icon.
- **FR-010**: Invite items MUST carry an `ExpiresAtEpoch` (unix seconds) attribute
  configured as the DynamoDB TTL attribute for that item type; unredeemed = `ExpiresAt`,
  redeemed = `redeemedAt + 7 days`.
- **FR-011**: All new/changed client behaviour MUST degrade gracefully offline per the
  constitution — the collaborators sheet renders from cache, mutating actions surface a
  clear "needs connection" state rather than failing silently or hanging.

### Key Entities

- **Membership** (`FoodManager.Shared/Models/Membership.cs`) — unchanged shape; new
  read/delete endpoints over it.
- **Invite** — gains `ExpiresAtEpoch` (TTL attribute). Terraform `infra/dynamodb.tf` TTL
  config updated.

## Success Criteria *(mandatory)*

- **SC-001**: An owner can share a list from the list screen; a non-owner cannot, in UI
  and via direct API call.
- **SC-002**: The collaborators sheet shows real membership for a shared list; the icon is
  absent for an unshared list on both surfaces.
- **SC-003**: An owner removing a member, and a member leaving, both take effect
  server-side and the list disappears from the affected device silently.
- **SC-004**: An unredeemed expired invite and a >7-day-old redeemed invite are both
  absent from DynamoDB; contract tests cover the `ExpiresAtEpoch` values.
- **SC-005**: `dotnet test FoodManager.slnx` (incl. the DynamoDB contract tests) and
  `flutter test` green. Sync `integration_test/` suites run on the `FoodManager_API35`
  emulator (this touches the sharing/sync path).

## Out of Scope

- Google-identity-based membership / real names + emails (its own future spec — collides
  with the Alexa identity model).
- Ownership transfer.
- Reusable / multi-use invite codes.
- A scheduled cleanup Lambda (native TTL only).
- Real-time push of "you were removed" (silent-on-next-sync is the decision).
- Notifications to collaborators on any event.

## Dependencies & Assumptions

- `FmCollaboratorsSheet` (`lib/design/lists/collaborators_sheet.dart`) exists with
  `onRemovePerson` — wire to real data, adapt `FmCollaboratorPerson` to the Label-only
  model.
- `lists_home_page.dart:_openCollaborators` currently shows the stub snackbar — replace.
- `top_nav_bar.dart` already has unused `showCollaboratorsIcon` / `onCollaboratorsTap`.
- Server: `HouseholdsController`, `IMembershipRepository` (`GetAllForHouseholdAsync`,
  `DeleteAsync`, `ExistsAsync` exist); Json/Sqlite + DynamoDb implementations both need
  the new operations covered by contract tests.
- `DESIGN.md` for the icon and sheet styling; screenshot approval before merge.

## Execution Notes

Next: `/speckit.plan`. Second workstream — build on `main` after 015 merges. Item 6 (the
icon swap) is a trivial change that can land early.
