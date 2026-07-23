# Contract: List-Level Household Sync (rename / delete / ownership / membership)

Extends the existing 005-list-sharing HTTP + SignalR contract (`HouseholdsController`, `HouseholdItemsController`, `Hubs/ShoppingHub.cs`) with the list-level mutation types this feature adds: rename, owner-gated delete, owner-only listing of members (each shown under an owner-assigned label rather than a raw device id, research.md §9), owner-initiated member removal, and self-initiated "leave" for a non-owner (research.md §10, same endpoint as removal, a second authorization branch). Item-level endpoints (`/households/{householdId}/items[/...]`) are unchanged and out of scope here.

## 1. `GenerateInviteRequest` — two fields added

`POST /households/invites` (`Controllers/HouseholdsController.cs`) gains a required `Name` field (the shared list's display name) and a required `InviteeLabel` field (the name the owner is assigning to whoever redeems this specific code, FR-029):

```csharp
public sealed class GenerateInviteRequest
{
    public string? DeviceId { get; set; }
    public Guid? HouseholdId { get; set; }
    public string? Name { get; set; }              // NEW — the list's current name at share time
    public string? InviteeLabel { get; set; }       // NEW — name assigned to whoever redeems this code (FR-029)
    public List<ShoppingItemDto>? Items { get; set; }
    public List<CategoryDto>? Categories { get; set; }
}
```

- `Name` is required (400 if missing/whitespace) **only** on the branch that creates a new household (`HouseholdId` absent); ignored when re-inviting to an existing household.
- `InviteeLabel` is always required (400 if missing/whitespace), on both the create-household and re-invite-to-existing-household branches — every invite code gets its own assigned label, since each represents one intended recipient (FR-029, Edge Case: a second code for a second person carries its own separate label).
- On creation: `Household.Name = request.Name`, `Household.OwnerDeviceId = request.DeviceId` (both new columns — `data-model.md`). On every invite generation (create or re-invite branch): `Invite.Label = request.InviteeLabel`.
- `RedeemInviteResponse` gains the list's current name so a joining device can display it immediately:

```csharp
public sealed record RedeemInviteResponse(
    Guid HouseholdId, string Name, IReadOnlyList<ShoppingItemDto> Items, IReadOnlyList<CategoryDto> Categories);
```

- `RedeemInvite` (in `HouseholdsController`) copies `invite.Label` onto the `Membership` row it creates (`_memberships.CreateAsync` gains a `label` parameter) — this is how a redeeming device's row ends up showing the owner-assigned name in the members drawer (FR-030), with no email/account/verification anywhere in the flow.

## 2. Rename a shared list

```
PATCH /households/{householdId}
```

Request:
```csharp
public sealed class RenameHouseholdRequest
{
    public string? DeviceId { get; set; }
    public string? Name { get; set; }
}
```

Behavior (mirrors `HouseholdItemsController`'s existing authorize-then-mutate shape):
1. `400` if `DeviceId` or `Name` (post-trim) is missing/empty.
2. `403` (`Problem`, title "Device is not a member of this household.") if `DeviceId` is not a member (`IMembershipRepository.ExistsAsync`) — any member, not just the owner, may rename (per spec clarification — only *delete* is owner-restricted).
3. On success: update `Household.Name`, bump its server-side `UpdatedAt`, broadcast `ListRenamed`, return `200 OK` with `{ Name }`.
4. Concurrent renames resolve last-write-wins by server-assigned `UpdatedAt`, identical to `JsonShoppingListRepository.UpdateAsync`'s existing item-rename precedent (FR-021).

## 3. Delete a shared list (owner-gated)

```
DELETE /households/{householdId}?deviceId={deviceId}
```

Behavior:
1. `400` if `deviceId` missing.
2. `403` (`Problem`, title "Only the list's owner can delete it.") if `deviceId != Household.OwnerDeviceId` — enforced server-side regardless of what the client UI offers, since FR-020 is a security boundary, not just a display rule.
3. `404` if the household no longer exists — **treated as success** (idempotent, matching the existing idempotent-delete pattern in `HouseholdItemsController` for at-least-once outbox retries): respond `204 No Content` either way once ownership is confirmed or the household is already gone.
4. On success: delete the household's data directory (`HouseholdDataPaths`), remove all `Membership` rows for that household, broadcast `ListDeleted`, return `204 No Content`.
5. FR-022: deletion removes the list for every member, not just the owner — this happens because `ListDeleted` triggers every other connected client to remove the list locally (§5 below), and any client that reconnects later fetches current household state and discovers it's gone (see §6, offline reconciliation).

## 3b. List membership: view and remove (FR-024–FR-028, FR-031–FR-036)

### List members (owner-only, FR-025/FR-035)

```
GET /households/{householdId}/members?deviceId={deviceId}
```

- `400` if `deviceId` missing.
- `403` (`Problem`, title "Only the list's owner can view its members.") if `deviceId != Household.OwnerDeviceId` — unlike the original design, this is owner-gated, not open to every member (research.md §10); a non-owner has no code path that ever calls this endpoint, since the client never renders a members drawer for them (FR-025).
- `200 OK` with a list of `{DeviceId, Label, IsOwner}`:

```csharp
public sealed record HouseholdMemberDto(string DeviceId, string Label, bool IsOwner);
```

`Label` is the owner-assigned name from FR-029/FR-030 (empty/unset only for the owner's own row, which was never invited via a code) — the drawer shows `Label` for every row except the owner's own, which the client renders as "(You)"/"(Owner)" instead by comparing `DeviceId` against its own and against `IsOwner`. `DeviceId` itself is never shown in the UI; it's wire-level plumbing only (e.g. for the remove-member/leave call below).

### Remove a member — owner-initiated removal, or self-initiated leave (FR-026–FR-028, FR-033/FR-034)

```
DELETE /households/{householdId}/members/{targetDeviceId}?deviceId={deviceId}
```

One endpoint, two authorization branches (research.md §10):

1. `400` if `deviceId` missing.
2. **Owner removing someone else** (FR-026/FR-028): allowed when `deviceId == Household.OwnerDeviceId` and `targetDeviceId != Household.OwnerDeviceId`.
3. **Self-initiated leave** (FR-033/FR-034): allowed when `deviceId == targetDeviceId` and `deviceId != Household.OwnerDeviceId` — any non-owner member may remove their own membership; the client only ever calls this with `targetDeviceId` equal to its own `deviceId` (the "Leave list" action never targets anyone else).
4. `403` (`Problem`, title "Only the list's owner can remove a member.") for any other combination — in particular, a non-owner attempting to remove a *different* member, or anyone attempting to remove the owner (including the owner attempting to remove themselves — there is no leave/transfer flow for owners, spec Edge Case).
5. `204 No Content` on success (idempotent — also `204` if `targetDeviceId` was already not a member, matching the existing idempotent-delete convention) — deletes the `Membership` row and broadcasts `MemberRemoved`. The removed device's `ShoppingHubClient` removes the list locally on receipt (FR-028/FR-034) regardless of which branch triggered it — the client doesn't need to distinguish "I was removed" from "I chose to leave" once the mutation has already been decided locally.

## 4. `ShoppingHub` — new broadcasts

Added to `Hubs/ShoppingHub.cs`, following the exact pattern of the existing household-scoped item overloads:

```csharp
public static Task NotifyListRenamed(IHubContext<ShoppingHub> hub, string householdId, string name)
    => hub.Clients.Group(householdId).SendAsync("ListRenamed", name);

public static Task NotifyListDeleted(IHubContext<ShoppingHub> hub, string householdId)
    => hub.Clients.Group(householdId).SendAsync("ListDeleted");

public static Task NotifyMemberRemoved(IHubContext<ShoppingHub> hub, string householdId, string deviceId)
    => hub.Clients.Group(householdId).SendAsync("MemberRemoved", deviceId);
```

## 5. Client — `ShoppingHubClient` new event handlers

`lib/services/shopping_hub_client.dart` registers new handlers alongside the existing `ItemAdded`/`ItemUpdated`/`ItemDeleted`:

- `on('ListRenamed', ...)` → `ListRepository.applyRemoteRename(householdId, name)` (updates the local list's `name` without re-triggering an outbound `list-rename` mutation).
- `on('ListDeleted', ...)` → `ListRepository.applyRemoteDelete(householdId)` (removes the local list entirely; if it was the active list, navigates back to Lists Home).
- `on('MemberRemoved', ...)` → if the removed `deviceId` matches this device's own, behaves exactly like `ListDeleted` for that list (FR-028); otherwise, if the members drawer for that list happens to be open, it simply drops that member's row.

## 6. Client — `HouseholdSyncService` new outbox mutation types

`lib/services/household_sync_service.dart` gains two mutation types alongside `shopping-item-add/update/delete`:

- `list-rename` → `PATCH /households/{householdId}` with `{deviceId, name}`.
- `list-delete` → `DELETE /households/{householdId}?deviceId={deviceId}` — only ever enqueued when `ShoppingList.ownerDeviceId == this device's deviceId` (UI never offers delete otherwise, FR-020), but the request still goes through the server's own authorization check (§3.2) rather than trusting the client.

**Offline reconciliation**: on hub reconnect, in addition to the existing outbox flush, the client fetches each shared list's current server-side name via a lightweight follow-up (reusing the existing per-household data already fetched for item sync) to catch a rename/delete that happened while offline and wasn't delivered live — matching the existing 30-second fallback-timer precedent in `ShoppingHubClient` for missed item events.
