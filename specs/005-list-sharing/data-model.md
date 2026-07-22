# Phase 1 Data Model: List Sharing

## Household (server, SQLite via `sqlite-net-pcl`, `FoodManager.Shared`)

Anchors a shared shopping list. Created the first time a list is shared (invite generation) and reused for every subsequent invite/mutation against that list.

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | Stable household identifier, referenced by `Membership`, `Invite`, and the per-household file path (research.md §4). |
| `CreatedAt` | `DateTimeOffset` | UTC, set on creation. |

**Validation rules**: none beyond existence — a household has no user-editable fields in this feature (no household name/settings; out of scope).

**Lifecycle**: Created once, on the first invite generated for a previously-local-only list (FR-003). Never deleted or updated in this feature (no "unshare"/delete-household path — out of scope per spec).

## Membership (server, SQLite)

Links a device identity to a household — deliberately separate from *how* that identity was established (FR-005), so a future identity type (e.g. Google Sign-In) can be layered in without reshaping this table.

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | |
| `HouseholdId` | `Guid` (FK → `Household.Id`) | |
| `DeviceId` | `string` | Client-generated UUID (research.md §2). Unique per `(HouseholdId, DeviceId)` pair. |
| `JoinedAt` | `DateTimeOffset` | UTC. Set when the row is created — either when the inviting device's household is first created, or when a joining device redeems an invite. |

**Validation rules**:
- `(HouseholdId, DeviceId)` is unique — a device cannot hold two memberships in the same household.
- No constraint limiting household size (spec Assumption: no member cap for v1).

**Lifecycle**: Created on household creation (for the inviting device) and on invite redemption (for the joining device). No removal path in this feature — member removal is explicitly out of scope (FR-015).

## Invite (server, SQLite)

A single-use, time-limited code a household member generates so another device can join.

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | |
| `HouseholdId` | `Guid` (FK → `Household.Id`) | |
| `Code` | `string` | 5-digit numeric, zero-padded (e.g. `"04821"`), unique among currently-*active* (unredeemed and unexpired) invites; regenerated on collision (research.md §11). The shareable value (FR-001) — no deep-link/URL, per Clarifications Q3. |
| `CreatedAt` | `DateTimeOffset` | UTC. |
| `ExpiresAt` | `DateTimeOffset` | `CreatedAt + 1 hour` (FR-012). |
| `RedeemedAt` | `DateTimeOffset?` | Null until redeemed; set atomically on successful redemption (research.md §3). |
| `RedeemedByDeviceId` | `string?` | Set together with `RedeemedAt`. |

**Validation rules** (FR-012):
- Valid for redemption only when `RedeemedAt IS NULL AND ExpiresAt > now`.
- Redemption is an atomic conditional update (`UPDATE ... WHERE RedeemedAt IS NULL AND ExpiresAt > @now`) so two simultaneous redemption attempts can't both succeed (research.md §3).
- `Code` uniqueness is enforced only among currently-active invites — generation retries on collision against active rows, but an expired or already-redeemed code's value may be reused by a later, unrelated invite (research.md §11).

**Lifecycle**: `Pending` → `Redeemed` (terminal, success) or `Pending` → `Expired` (terminal, no state change needed — just fails the validity check once `ExpiresAt` passes). No cancellation/revocation path in this feature.

## Shopping List / Item (server, JSON file per household)

Existing `ShoppingItem` shape (`FoodManager.Shared/Models/ShoppingItem.cs`), unchanged, but the *file* it lives in is now resolved per household (research.md §4) instead of one fixed global path: `Data/households/{householdId}/shopping-list.json`. A device's local list (`ShoppingListRepository`, `lib/models/shopping_item.dart`) is unaffected in shape — it gains no new fields; sharing state lives alongside it (see `HouseholdInfo` below), not on the item itself.

**New rule (FR-011, research.md §5)**: `UpdatedAt` on the server copy of an item is always assigned by the server at the moment a mutation is applied — never trusted from the client's request body. A mutation is applied only if the server is about to assign a timestamp later than the item's current stored `UpdatedAt` (always true for the server's own now-based assignment unless two mutations for the same item are being processed concurrently, in which case the existing per-repository semaphore serializes them so this reduces to "last one processed wins," which is exactly last-write-wins by receipt order).

**Delete-vs-edit rule (FR-011, research.md §10)**: An update for an item that no longer exists (already deleted) *upserts* — it re-creates the item under the same id with the incoming fields and a fresh server-assigned `UpdatedAt`, rather than failing. A delete for an item that still exists always removes it, regardless of any in-flight edit. Because both go through the same per-household semaphore, whichever is processed later wins, extending the same last-write-wins model to this case instead of a separate delete-specific rule.

**Id authority**: `Id` is always client-assigned, never server-generated. An item already has an id from `ShoppingListRepository.add()` (Dart) before it's ever synced — whether the item was added while local-only and only later shared, or added while already shared and offline. The server persists whatever `id` it's given (add, or upsert-on-PUT-after-delete) rather than minting its own, so the client's local copy and the household's server copy of an item never diverge on identity. Only `CreatedAt`/`UpdatedAt` are server-assigned.

## Outbox Entry (client, existing `OutboxRecord`, `lib/models/outbox_record.dart` — no shape change)

The generic queue record from feature 004, reused as-is. New `type` values introduced by this feature (no server-side schema change needed, per 004's design intent):

| `type` | `payload` shape |
|---|---|
| `shopping-item-add` | `{ householdId, deviceId, item: { id, name, quantity, unit, categoryId, source } }` |
| `shopping-item-update` | `{ householdId, deviceId, item: { id, name, quantity, unit, categoryId, note, isPurchased, isStruck, checkedAt } }` |
| `shopping-item-delete` | `{ householdId, deviceId, itemId }` |

`purchase` and `recategorize` are both represented as `shopping-item-update` (matching the existing `ShoppingListRepository.update()`/`reassignCategory()` client methods, which already treat these as field-level updates, not distinct operation types) — consistent with how the server's `IShoppingListRepository.UpdateAsync` already works today.

**Validation rules**: same as 004 — `type` and `payload` required at enqueue time.

**Lifecycle**: identical to 004's (enqueue → bounded at 200, oldest-first eviction → flush attempt in queue order → ack/removal only on confirmed server success), but flushed by a new consumer (`HouseholdSyncService`, not `ErrorReportingService`) against the new household mutation endpoints (contracts/household-sync-api.md), on the trigger set defined in research.md §9 rather than 004's timer/lifecycle-only trigger.

## HouseholdInfo (client-local, new small JSON document via `JsonStore`, e.g. `household.json`)

Tracks this device's sharing state. Absent/default state means "fully local, zero server calls" (FR-006).

| Field | Type | Notes |
|---|---|---|
| `deviceId` | `String` (uuid) | Generated once on first app run (research.md §2), persists for the life of the install. |
| `householdId` | `String?` | Null until this device's list is shared or it joins one. Once set, the list is server-authoritative (FR-003/FR-004). |

**Lifecycle**: `deviceId` is written once, immutable thereafter. `householdId` transitions null → set exactly once per device, either via generating the first invite for this device's list or via redeeming another household's invite (research.md §6: redemption replaces, not merges, this device's prior local list/category state).

## Relationships

```
Household 1───* Membership *───1 (DeviceId, client-local identity — no server-side Device table)
Household 1───* Invite
Household 1───1 shopping-list.json / categories.json (per-household file pair)
OutboxRecord (client) ──flush──> household mutation endpoints (server) ──applies to──> per-household ShoppingItem file ──pushes via──> ShoppingHub group (= householdId) ──> other members' devices
```

No `Device` table exists server-side — a device is only ever referenced by its opaque `deviceId` string inside `Membership`/`Invite` rows; it has no independent server-side record of its own (matches FR-005's minimal identity model, research.md §8).
