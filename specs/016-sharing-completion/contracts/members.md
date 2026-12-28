# Contract: Household Members

> **Revised 2026-12-21 (list-sharing security):** members are returned as `{memberId, label, isOwner, joinedAt, isYou}` — `memberId` is the membership's random id, never a device id. `DELETE …/members/{memberId}` takes that id, or `me` to leave. Every call also needs the caller's `X-Device-Secret` header (401 without it). See `RELEASE-CHECKLIST.md` §2k.

Added to `src/FoodManager.Api/Controllers/HouseholdsController.cs`, alongside the existing
`invites`/`redeem`/rename/delete actions on the same controller. Caller identity continues
to be a plain `deviceId` (no bearer/session auth exists on this controller today — matches
every other action here).

## `GET /households/{householdId}/members?deviceId={callerDeviceId}`

**Auth**: `callerDeviceId` must be an existing member of `householdId`
(`IMembershipRepository.ExistsAsync`); otherwise `403`.

**Success — 200**:
```json
[
  { "deviceId": "device-abc", "label": "Mum", "isOwner": true, "joinedAt": "2026-08-01T09:00:00Z" },
  { "deviceId": "device-xyz", "label": "Sam's phone", "isOwner": false, "joinedAt": "2026-09-05T14:22:00Z" }
]
```
Ordered by `joinedAt` ascending (owner is always first since they "join" at household
creation).

**Errors**:
- `404` — household does not exist. The app treats this as an answer, not an error: nothing is reported and the cached members for that household are dropped (#130).
- `403` — `callerDeviceId` is not a member of this household (`{"error": "Not a member of this household."}`).

## `DELETE /households/{householdId}/members/{deviceId}?callerDeviceId={callerDeviceId}`

Two semantics collapse into one endpoint, distinguished by whether `callerDeviceId` equals
the path `{deviceId}` (self-leave) or equals `household.OwnerDeviceId` (owner-removes).

**Success — 204**: membership deleted. Idempotent — deleting an already-absent membership
also returns `204` (matches `IMembershipRepository.DeleteAsync`'s existing idempotent
contract).

**Errors**:
- `404` — household does not exist.
- `403` — `callerDeviceId` is neither the household owner nor the target `{deviceId}`
  (`{"error": "Only the owner can remove another member."}`).
- `409` — `callerDeviceId == deviceId == household.OwnerDeviceId` AND at least one other
  membership exists (`{"error": "The owner can't leave while other members are on this list. Delete the list instead."}`) — FR-005.

## `POST /households/invites` (existing endpoint, new check only)

Unchanged request/response shape. New failure mode inserted before the existing
`ExistsAsync` membership check:

**Errors (new)**:
- `403` — `deviceId != household.OwnerDeviceId`
  (`{"error": "Only the list's owner can generate an invite."}`) — FR-007.

## Client mapping

`lib/services/membership_service.dart` (new):
- `getMembers(householdId)` → `GET` above, deserialized to `List<MembershipInfo>`
  (`{deviceId, label, isOwner, joinedAt}`).
- `removeMember(householdId, deviceId)` → `DELETE` above with the caller's own deviceId as
  `callerDeviceId`.
- `leave(householdId)` → same `DELETE`, called with `deviceId == callerDeviceId == this
  device's own id`.

Both mutating calls check `ConnectivityService.isOffline` first and surface a "needs
connection" state instead of calling out (FR-011).
