# Phase 1 Data Model: Sharing Completion

No new entities and no changes to stored shapes except one new DynamoDB-item-only
attribute on `Invite`. This feature is almost entirely new read/delete surface over data
that already exists.

## Membership (unchanged)

`src/FoodManager.Shared/Models/Membership.cs` — stored shape is unchanged:

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` | primary key |
| `HouseholdId` | `Guid` | FK to household |
| `DeviceId` | `string` | the joining device's stable id |
| `JoinedAt` | `DateTimeOffset` | set at redemption time |
| `Label` | `string` | owner-assigned at invite-generation time; the *only* human-readable identity ever shown for a member (spec clarification — no email/name server-side) |

No `IsOwner` field is added. Owner-ness is derived, never stored, by comparing
`Membership.DeviceId == Household.OwnerDeviceId` — see FR-002's DTO below.

### New DTO: `MemberDto` (response shape only, not a persisted model)

Returned by `GET /households/{householdId}/members` (FR-002):

```json
{ "deviceId": "string", "label": "string", "isOwner": true, "joinedAt": "2026-09-10T12:00:00Z" }
```

Projected in the controller as:
```csharp
memberships.Select(m => new MemberDto(
    m.DeviceId, m.Label, m.DeviceId == household.OwnerDeviceId, m.JoinedAt));
```

## Invite (one new attribute, DynamoDB-item-level only)

`src/FoodManager.Shared/Models/Invite.cs` shape is unchanged (`ExpiresAtEpoch` is NOT added
to the shared C# model — it's a DynamoDB-only concern, exactly like `AuthorizationCode`,
where the shared model likewise has no `ExpiresAtEpoch` property). Only
`DynamoDbInviteRepository`'s item-writing code changes:

| DynamoDB attribute | Type | Set when | Value |
|---|---|---|---|
| `ExpiresAtEpoch` | `N` (unix seconds) | Invite created | `invite.ExpiresAt.ToUnixTimeSeconds()` |
| `ExpiresAtEpoch` | `N` (unix seconds) | Invite redeemed (overwrite) | `redeemedAt.AddDays(7).ToUnixTimeSeconds()` |

This is the table's existing TTL attribute (`infra/dynamodb.tf`, already enabled) — no new
Terraform resource, no new attribute *definition* needed (TTL attributes are untyped at the
table-schema level; only present on items that set them).

SQLite has no equivalent TTL mechanism (dev-only backend, not production) — no change to
`SqliteInviteRepository`; unredeemed/expired invites there are already correctly rejected at
redeem-time via the existing `ExpiresAt` check and simply accumulate rows in local dev,
which is out of scope (spec explicitly scopes cleanup to the DynamoDB production backend).

## State / Transitions

**Membership lifecycle** (no new states, just new transitions exposed via API):

```
[not a member] --(redeem invite)--> [member, Label set]
[member] --(owner: DELETE /members/{deviceId})--> [not a member]   // FR-004, remove
[member] --(self: DELETE /members/{ownDeviceId})--> [not a member] // FR-004, leave
[owner, other members exist] --(self: DELETE own membership)--> REJECTED 409 // FR-005
```

**Invite lifecycle** (TTL added to existing states):

```
[created]  ExpiresAtEpoch = ExpiresAt
   |
   +--(redeemed before ExpiresAt)--> [redeemed]  ExpiresAtEpoch = redeemedAt + 7d
   |                                      |
   |                                      +--(~7 days later)--> [deleted by DynamoDB TTL sweep]
   |
   +--(not redeemed, ExpiresAt passes)--> [deleted by DynamoDB TTL sweep]
```

## Validation Rules (from Functional Requirements)

- `GET /households/{householdId}/members`: caller must be an existing member of that
  household (FR-002 implies "any authenticated member" — reuses `ExistsAsync` check
  already used elsewhere in this controller).
- `DELETE /households/{householdId}/members/{deviceId}`: allowed iff
  `caller == household.OwnerDeviceId` OR `caller == deviceId` (FR-004); rejected when
  `caller == deviceId == household.OwnerDeviceId` AND other members remain (FR-005).
- `POST /households/invites`: rejected (403) when `caller != household.OwnerDeviceId`
  (FR-007) — new check, endpoint otherwise unchanged.
