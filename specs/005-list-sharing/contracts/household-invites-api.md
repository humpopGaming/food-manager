# Contract: Household & Invite Endpoints

New `HouseholdsController` in `FoodManager.Api`. Both endpoints are the only ones a device calls before it has an established `householdId` — everything else (contracts/household-sync-api.md, the hub) requires one.

## `POST /households/invites`

Generates a single-use, 1-hour invite (FR-001, FR-012). If the calling device has no household yet, also creates the household and the inviting device's `Membership` in the same call (FR-003). If the device already belongs to a household, reuses it rather than creating a duplicate (Acceptance Scenario 1.2).

### Request

```json
{
  "deviceId": "string (uuid)",
  "householdId": "string (uuid) | null"
}
```

- `deviceId` — required. The generating device's locally-generated identity (data-model.md `HouseholdInfo.deviceId`).
- `householdId` — optional. Present when this device already shares a household (generating a fresh invite for an existing household); null/absent when promoting a local-only list for the first time.

### Responses

| Status | When | Body |
|---|---|---|
| `201 Created` | Invite created (and household/membership created if this was the first share). | `{ "householdId": "guid", "inviteCode": "string (5-digit numeric, zero-padded, e.g. \"04821\")", "expiresAt": "ISO8601" }` |
| `400 Bad Request` | `deviceId` missing, or `householdId` provided but the device is not a member of it. | RFC 7807 problem details. |
| `403 Forbidden` | `householdId` provided but the calling device is not that household's owner. | RFC 7807 problem details. |
| `404 Not Found` | `householdId` provided but the server has no such household (deleted, or the list was shared against another environment). The client then shares the list afresh: it repeats the call without `householdId`, sending `name`, `items` and `categories`, and stores the new `householdId` (added 2026-12-15). | RFC 7807 problem details. |

### Notes for client implementation

- On `201`, the client persists `householdId` into `HouseholdInfo` (data-model.md) — this is the moment the list becomes server-authoritative (FR-003) and the client should establish its `ShoppingHub` connection (contracts/shopping-hub.md) and start the `HouseholdSyncService` flush loop (research.md §9).
- This call requires connectivity (spec Assumption) — if it fails, the list remains local-only and no partial state is persisted client-side.

## `POST /invites/{code}/redeem`

Joins the household behind a valid, unredeemed, unexpired invite code (FR-002, FR-004). `{code}` is the 5-digit numeric string returned by `POST /households/invites` (zero-padded — the joining device enters it exactly as displayed, including any leading zeros).

### Request

```json
{
  "deviceId": "string (uuid)"
}
```

### Responses

| Status | When | Body |
|---|---|---|
| `200 OK` | Code was valid and is now atomically marked redeemed (research.md §3); a `Membership` row is created for `deviceId`. | `{ "householdId": "guid", "items": [ShoppingItemDto, ...], "categories": [CategoryDto, ...] }` |
| `404 Not Found` | Code does not exist. | RFC 7807 problem details. |
| `409 Conflict` | Code exists but has already been redeemed, or has expired (Acceptance Scenario 2.4 — distinct from "unrecognized"). | RFC 7807 problem details, with a `reason` of `"already-redeemed"` or `"expired"` so the client can show a specific message. |

### Notes for client implementation

- On `200`, the client **replaces** its local shopping-list/category state with the returned snapshot (research.md §6 — this is destructive to whatever was previously on the joining device; the client must confirm with the user before calling this endpoint, not after), persists `householdId` into `HouseholdInfo`, and establishes the hub connection / sync loop exactly as after generating an invite.
- `ShoppingItemDto`/`CategoryDto` reuse the existing shapes already sent over `ShoppingHub` today (`FoodManager.Shared.Dtos.ShoppingItemDto`) — no new DTO shape is introduced for the snapshot.
- On the generating side (`POST /households/invites` with `householdId` null), the `items`/`categories` snapshot the client sends also carries each item's already-existing local `Id` (`ShoppingItemDto.Id`), which the server persists as-is when seeding the household's JSON files — matching `POST /households/{householdId}/items`'s client-supplied-id rule (contracts/household-sync-api.md), so a device's items keep the same id before and after their list is first shared.
