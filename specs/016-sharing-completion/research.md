# Phase 0 Research: Sharing Completion

No open "NEEDS CLARIFICATION" markers remain — spec.md's Clarifications session
(2026-09-10) resolved all product questions. This phase resolves the remaining
*implementation* unknowns found while reading the current code.

## 1. Owner-only enforcement on invite generation (FR-007)

- **Decision**: Add an ownership check to `HouseholdsController.GenerateInvite`
  (`src/FoodManager.Api/Controllers/HouseholdsController.cs:74-109`) identical in shape to
  the existing check in `DeleteHousehold` (`household.OwnerDeviceId != deviceId` → 403).
  Fetch the household via `IHouseholdRepository` (already a constructor dependency) before
  the existing `_memberships.ExistsAsync` check, and 403 with a clear message
  ("Only the list's owner can generate an invite.") if `OwnerDeviceId != deviceId`.
- **Rationale**: Matches the established auth pattern in this controller exactly — no new
  auth middleware, no session/bearer token needed (this endpoint already identifies the
  caller by `deviceId` in the request body, same as every other action here).
- **Alternatives considered**: A shared `[RequireOwner]` action filter — rejected as
  premature abstraction (YAGNI); only two of four actions in this controller need an owner
  check, and both are single `if` statements.

## 2. Membership read/delete endpoints (FR-002, FR-004)

- **Decision**: Add `GET /households/{householdId}/members` and
  `DELETE /households/{householdId}/members/{deviceId}` to `HouseholdsController`. Both take
  the caller's `deviceId` (query param, matching the existing `DELETE` household action's
  `[FromQuery]` pattern) to determine caller identity and authorize:
  - GET: any existing member (`_memberships.ExistsAsync(householdId, callerDeviceId)`) may
    read the full list.
  - DELETE: allowed when `callerDeviceId == household.OwnerDeviceId` (remove any target) OR
    `callerDeviceId == targetDeviceId` (self-leave). Reject (409) when
    `callerDeviceId == targetDeviceId == household.OwnerDeviceId` AND
    `GetAllForHouseholdAsync(householdId).Count > 1` (owner leaving while others remain —
    FR-005).
- **Rationale**: `IMembershipRepository` already exposes every method needed
  (`GetAllForHouseholdAsync`, `DeleteAsync`, `ExistsAsync`) — confirmed by reading
  `Services/IMembershipRepository.cs` and both implementations. No repository interface
  change required. The GET response projects `isOwner` at the controller layer
  (`m.DeviceId == household.OwnerDeviceId`) rather than adding an `IsOwner` field to the
  `Membership` model — the model is a stored fact (who joined when), owner-ness is derived
  from `Household.OwnerDeviceId` which can change identity only via full ownership transfer
  (out of scope), so storing it twice would be a duplicated source of truth.
- **Alternatives considered**: Storing `IsOwner` on `Membership` directly — rejected because
  it would need to be kept in sync with `Household.OwnerDeviceId` for no benefit (spec's Key
  Entities section already documents `Membership` as "unchanged shape").

## 3. Silent removal propagation (FR-006)

- **Decision**: No new sync mechanism. The existing sync/poll path (whatever currently
  detects "list deleted remotely", referenced in spec.md's Edge Cases as
  `shopping_list_page.dart:~133`) already handles a list disappearing from the household the
  device can see. A removed member's device will get a 403/404 on its next authenticated
  household read the same way a deleted household does today — client-side, the existing
  "list deleted remotely" handling is reused as-is, not extended, since removing a member is
  observably identical to the household becoming inaccessible to that device.
- **Rationale**: Explicit non-goal in spec.md ("Real-time push of 'you were removed'" is out
  of scope) — polling-driven, silent, matches how list-deletion propagation already works.
- **Alternatives considered**: SignalR push via the existing (currently-unused)
  `ShoppingHub` — rejected: out of scope per spec, and would be new infrastructure for a
  feature explicitly scoped to next-sync-only.

## 4. Invite TTL (FR-010, US3)

- **Decision**: DynamoDB table-wide TTL is already enabled on attribute `ExpiresAtEpoch`
  (`infra/dynamodb.tf` — single `ttl` block, confirmed by reading the file) — this same
  attribute name is already used by `DynamoDbAuthorizationCodeRepository`
  (`GenerateAsync`, sets both `ExpiresAt` (ISO string, human-readable) and `ExpiresAtEpoch`
  (`N`, unix seconds) on the same item). `DynamoDbInviteRepository.ToItem`
  (`Services/DynamoDbInviteRepository.cs:196-211`) currently omits `ExpiresAtEpoch` entirely.
  Add it:
  - On creation (`GenerateAsync`-equivalent): `ExpiresAtEpoch = invite.ExpiresAt.ToUnixTimeSeconds()`.
  - On redemption (`RedeemAndCreateMembershipAsync`'s `TransactWriteItemsAsync`, lines
    109-177): the update expression that sets `RedeemedAt`/`RedeemedByDeviceId` also sets
    `ExpiresAtEpoch = redeemedAt.AddDays(7).ToUnixTimeSeconds()`, extending the item's life
    past its original (likely much shorter) unredeemed expiry so "already used" errors
    (spec's acceptance scenario 2) keep working for the full 7 days.
  - No Terraform change: the TTL attribute is table-wide already; only per-item-type
    population differs.
- **Rationale**: Exactly mirrors the already-shipped `AuthorizationCode` TTL pattern — no
  new infrastructure, satisfies the constitution's YAGNI principle and the spec's explicit
  "No scheduled Lambda" non-goal.
- **Alternatives considered**: A separate TTL config per entity type — not how DynamoDB TTL
  works (one attribute name per table); a scheduled cleanup Lambda — explicitly out of
  scope.
- **Open note for tasks.md**: DynamoDB TTL deletion is not instantaneous (AWS documents
  "typically within 48 hours" of expiry) — SC-004's contract-test wording ("absent from
  DynamoDB") must be interpreted as "has `ExpiresAtEpoch` set correctly", not "physically
  deleted within the test run"; the contract tests will assert the attribute value, not
  actual deletion (DynamoDB Local doesn't even run the TTL sweep). This must be called out
  in quickstart.md's manual verification steps for SC-004.

## 5. Client: `FmCollaboratorsSheet` reshape

- **Decision**: `FmCollaboratorPerson` (`lib/design/lists/collaborators_sheet.dart:51-61`)
  changes from `{id, name, email}` to `{id (deviceId), label, isOwner, joinedAt}`. The sheet
  gains a self-leave affordance distinct from `onRemovePerson` (owner-removes-other), since
  FR-004/FR-005 are two different actions with different authorization and different
  confirmation copy ("Remove this person?" vs "Leave this list?"). Row rendering swaps
  `person.name`/`person.email` for `person.label` + an "Owner" tag when `isOwner` + muted
  `joinedAt` text.
- **Rationale**: Directly derived from the spec's clarifications (Label-only identity, no
  email) and acceptance scenarios (owner tag, joined date as muted text, distinct
  remove/leave actions).
- **Alternatives considered**: Keeping `onRemovePerson` as the only callback and having the
  caller decide remove-vs-leave by comparing ids — rejected: pushes business logic
  (self-vs-other) into the widget's caller inconsistently; clearer to have the sheet itself
  know which affordance to show per row (leave only shown for the current device's own row,
  remove only shown to the owner for other rows) via an explicit `currentDeviceId` +
  `isCurrentUserOwner` param.

## 6. Client: new `MembershipService`

- **Decision**: New `lib/services/membership_service.dart`, following `InviteService`'s
  existing raw `dart:io HttpClient` pattern (no new HTTP package dependency — YAGNI).
  Methods: `Future<List<MembershipInfo>> getMembers(String householdId)`,
  `Future<void> removeMember(String householdId, String deviceId)`,
  `Future<void> leave(String householdId)`. Added to the `AppServices` bundle
  (constructor-built, per constitution II).
- **Rationale**: `InviteService` already owns household/invite HTTP calls but its
  constructor and private `_post` helper are invite-shaped; membership read/delete are a
  distinct concern (GET + DELETE, not POST) and keeping them in a separate small service
  avoids overloading `InviteService` — still no DI framework, still plain constructor
  injection.
- **Alternatives considered**: Extending `InviteService` directly — rejected only because
  its existing private HTTP helpers (`_post`) don't cover GET/DELETE; would require adding
  new private helpers to a class already named for a narrower concern. Given `InviteService`
  is small, this is a judgment call, not a hard rule — acceptable to fold in instead if
  tasks.md's author prefers one fewer file, as long as `lib/pages` still only binds.

## 7. Offline graceful degradation (FR-011)

- **Decision**: `MembershipService.getMembers` results are cached the same way
  `VoiceLinkStatusStore` caches `VoiceLinkStatus` (`JsonStore`-backed last-known value) so
  the sheet can render from cache when offline; mutating actions (`removeMember`, `leave`)
  check `ConnectivityService.isOffline` before attempting the call and, if offline, surface
  a "Needs connection" inline state (button disabled + caption) rather than issuing a
  request that will hang or fail unclearly.
- **Rationale**: Directly reuses the two client mechanisms spec 012 already built for
  exactly this constitutional requirement (`ConnectivityService`, the cache-then-refresh
  pattern) rather than inventing a third approach.
- **Alternatives considered**: A generic offline queue/outbox for mutations — rejected as
  premature; spec's edge case explicitly says "queue or show 'needs connection'", and
  showing the message is the minimal compliant behaviour matching existing patterns (no
  outbox exists elsewhere in the codebase to extend).

## 8. Icon corrections (FR-009)

- **Decision**: Confirmed by direct read. `_sharedBadge`/`_ownerBadge` in
  `lists_home_page.dart` (L494-528) are the FR-008 collaborators icon (`Icons.people`,
  already correct) and an unrelated "joined-list" informational badge (`Icons.login`,
  never tappable) — neither is FR-009's target. The actual "share affordance icon" is
  `_SharePainter`, a custom-painted "connected nodes" glyph used in two places:
  `lib/design/lists/top_nav_bar.dart` (`showShareIcon`/`onShareTap`, L90-91/182-190/382-408)
  and `lib/design/lists/list_actions_sheet.dart` (`FmListActionsSheet`'s Share-list row,
  L268-270/471-496) — both are unused design-system code today (the currently-*wired*
  `lib/pages/list_actions_sheet.dart` share row, L276-280, is a plain icon-less
  `TextButton`). FR-009 replaces `_SharePainter` usage with `Icon(Icons.ios_share)` in both
  design-system files, and the new "Share list" `PopupMenuItem` added for FR-001 in
  `shopping_list_page.dart`'s overflow menu should carry the same `Icons.ios_share` leading
  icon for consistency with the rest of that menu's items (each existing item there already
  has a leading icon).
- **Rationale**: `Icons.ios_share`/`Icons.share` are unambiguous, platform-recognizable
  glyphs (spec explicitly names them); the custom node-graph glyph is the pre-existing
  design-system asset most likely to be what spec.md's grilling session flagged as
  "misleading" (it can read as a settings/network icon rather than share).
- **Alternatives considered**: Leaving `_SharePainter` in place and only fixing the
  soon-to-be-wired `PopupMenuItem` — rejected: FR-009 says "replacing the current icon"
  which, read against Dependencies' explicit call-out of `top_nav_bar.dart`'s unused
  `showShareIcon`, means the design-system asset itself must change so any future adoption
  (and `list_actions_sheet.dart`'s existing usage) is corrected once, not left to drift.
