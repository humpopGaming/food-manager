# Data Model: Multi List Functionality

Scope: client (`src/FoodManager.Flutter`) JSON-backed models and server (`src/FoodManager.Shared`/`FoodManager.Api`) SQLite/JSON-backed models, and how they change from their current (single-list) shape. Field names are illustrative Dart/C# — exact casing follows each side's existing convention (camelCase JSON on the client, PascalCase C# properties on the server).

## Client models

### ShoppingList (new — `lib/models/shopping_list.dart`)

| Field | Type | Notes |
|---|---|---|
| `id` | `String` (uuid) | Stable identity, generated on creation |
| `name` | `String` | User-provided; rejects empty/whitespace-only (FR-005) |
| `displayOrder` | `int` | This list's position on Lists Home (drag-reorder, FR-015) |
| `categoryOrder` | `List<String>` | Ordered Category ids for this list only (FR-012); a Category not yet present here is appended at the end (Edge Case) |
| `items` | `List<ShoppingItem>` | Nested — see below |
| `householdId` | `String?` | Null = local-only/unshared (default); set once this list is shared (FR-013) |
| `ownerDeviceId` | `String?` | Cached from the server at share/join time; null when `householdId` is null. This single field now drives every owner-gated decision, not just delete: `ownerDeviceId == null \|\| ownerDeviceId == own deviceId` → this device owns the list (Lists Home shows the FR-024 badge; context menu offers Manage Categories/Delete/Share, FR-016/FR-032/FR-035); otherwise → shared-with-me (FR-031's distinct badge; context menu offers Leave instead, FR-033) |
| `createdAt` / `updatedAt` | `DateTime` | Standard bookkeeping, `updatedAt` bumped on rename |

Persisted inside `lists.json`: `{"lists": [ShoppingList, ...]}` (replaces `shopping-list.json`; see research.md §1).

**Validation rules**: `name` non-empty after `trim()` (FR-005). At least zero lists is now a valid state (FR-007) — no minimum-count invariant to enforce, unlike the pre-clarification draft.

**Lifecycle**: created (local-only) → optionally shared (`householdId`/`ownerDeviceId` set, immutable set-once — no re-sharing under a different household without first unsharing, which is out of scope) → optionally renamed any number of times by any member (syncs if shared, FR-021) → removed from one device only, by one of two paths: the owner deletes it (`ownerDeviceId == own deviceId`, FR-020), propagating to every member (FR-022); or a non-owner leaves it (`ownerDeviceId != own deviceId`, FR-033/FR-034), affecting only their own device.

### ShoppingItem (`lib/models/shopping_item.dart`) — unchanged fields

No new field required: nesting each item inside its parent `ShoppingList.items` (research.md §1) satisfies FR-004's "exactly one list" scoping without adding a `listId` column. Existing fields (`id, name, categoryId, quantity, unit, note, source, isPurchased, isStruck, checkedAt, createdAt, updatedAt`) are unchanged.

### Category (`lib/models/category.dart`) — changed

| Field | Change |
|---|---|
| `displayOrder` | **Removed.** Superseded by each `ShoppingList.categoryOrder` (research.md §2) |
| `id`, `name`, `isSystemDefault`, `createdAt` | Unchanged — Category identity stays global (FR-011) |

`kUncategorizedId` constant unchanged; still the fixed reassignment target on Category deletion (FR-017, Edge Case), applied across every list's items, not just the list the deletion was initiated from.

### HouseholdInfo (`lib/models/household_info.dart`) — changed

| Field | Change |
|---|---|
| `deviceId` | Unchanged — device identity is global, independent of any one list |
| `householdId` | **Removed** from this device-wide model — moves onto `ShoppingList.householdId` per list |

`household.json` now stores only `{"deviceId": "..."}`; per-list sharing state lives in `lists.json` instead.

### OutboxRecord (`lib/models/outbox_record.dart`) — unchanged shape, new `type` values

Existing shape (`id, type, payload, capturedAt`) is unchanged. Two new `type` values are added alongside the existing `shopping-item-add` / `shopping-item-update` / `shopping-item-delete`:

- `list-rename` — payload `{householdId, name}`
- `list-delete` — payload `{householdId}` (only ever enqueued by the owning device; UI never offers the action otherwise, per FR-020, but the server still authorizes independently — see contracts)

## Server models (`src/FoodManager.Shared` / `src/FoodManager.Api`)

### Household (`FoodManager.Shared/Models/Household.cs`) — changed

| Field | Change |
|---|---|
| `Id` (Guid, PK) | Unchanged |
| `CreatedAt` (DateTimeOffset) | Unchanged |
| `Name` (string) | **New.** The shared list's display name, initially set from the sharing device's local list name at invite-generation time; updated by the new rename endpoint |
| `OwnerDeviceId` (string) | **New.** Populated once, at creation, from the existing `GenerateInviteRequest.DeviceId` (already sent today, previously not persisted); never changed afterward — no ownership transfer (consistent with 005's FR-015) |

The existing 1:1 relationship — one `Household` row backs exactly one shared list's dataset (`HouseholdShoppingDataFactory` keys its per-household JSON directory by `householdId` alone) — is unchanged and continues to hold; this feature does not introduce a household backing more than one list.

### Membership, Invite (`FoodManager.Shared/Models/Membership.cs`, `Invite.cs`) — both gain a `Label` column

| Model | Field | Change |
|---|---|---|
| `Invite` | `Label` (string) | **New.** Set at generation time from `GenerateInviteRequest.InviteeLabel` (FR-029) — the name the owner assigned to whoever they intend to share this code with. Required, non-empty (same validation as a list name). |
| `Membership` | `Label` (string) | **New.** Copied from `Invite.Label` at redemption time (`RedeemInvite`), so the member's assigned name survives independently of the (single-use) invite it came from. |

No role/permission field is added to either — ownership is still tracked solely on `Household.OwnerDeviceId`; `Label` is a display string, not an identity or permission grant (research.md §9). `IMembershipRepository` (server), which today exposes only `CreateAsync`/`ExistsAsync`, gains:

- `Task<IReadOnlyList<Membership>> GetAllForHouseholdAsync(Guid householdId)` — powers the members drawer (FR-025), returning each member's `Label` alongside their `DeviceId`. Server-side callable only by the owner (contracts doc) — the client never invokes this for a list it doesn't own, since it never renders a drawer to fetch data for in that case (FR-025/FR-035).
- `Task DeleteAsync(Guid householdId, string deviceId)` — powers both owner-initiated removal (FR-026/FR-028) and self-initiated leave (FR-033/FR-034); idempotent (no error if already removed), matching the existing idempotent-delete convention. Server-side authorization has two branches — see contracts doc.

### MembersDrawer view data (client, transient — not persisted; owner-only)

Not a stored model; assembled per-view from `GET /households/{householdId}/members` (contracts doc) — only ever fetched/rendered when this device owns the list (`ownerDeviceId == own deviceId`). Each row: `{deviceId, label, isOwner, isSelf}` — `isOwner`/`isSelf` are computed client-side by comparing against `Household.OwnerDeviceId` and this device's own `deviceId`. The owner's own row displays "(Owner)"/"(You)" instead of `label` (they were never invited via a labeled code, so they have none); every other row displays `label` as assigned by the owner at invite-generation time (FR-029/FR-030) — never a raw device identifier, and never an email or account name. A non-owner device has no equivalent view at all (FR-031) — not a read-only variant, nothing.

## New sync contract surface (see `contracts/household-list-sync.md` for full request/response shapes)

| Direction | Mechanism | Payload |
|---|---|---|
| Client → Server | `PATCH /households/{householdId}` | Rename; any member may call it |
| Client → Server | `DELETE /households/{householdId}` | Delete; server rejects with `403` unless caller's `DeviceId` matches `Household.OwnerDeviceId` |
| Client → Server | `GET /households/{householdId}/members` | List members for the drawer (FR-025); owner-only — `403` for any other member (research.md §10) |
| Client → Server | `DELETE /households/{householdId}/members/{targetDeviceId}` | Remove a member (owner removing someone else) or leave (a non-owner removing themselves) — two authorization branches on one endpoint (FR-026/FR-033, contracts doc); the owner can never remove/leave themselves |
| Server → Clients | SignalR `ListRenamed(householdId, name)` | Broadcast to the household's connection group |
| Server → Clients | SignalR `ListDeleted(householdId)` | Broadcast to the household's connection group; clients remove the list locally on receipt |
| Server → Clients | SignalR `MemberRemoved(householdId, deviceId)` | Broadcast to the household's connection group; the targeted device removes the list locally on receipt (FR-028), others simply drop that member from their cached member list |

Both new endpoints follow the existing idempotency pattern from `HouseholdItemsController` (delete is safe to retry; a rename racing a delete resolves via last-write-wins on `Household`'s server-assigned update timestamp, matching FR-021).

## Summary of removed/moved fields

| Field | Was | Now |
|---|---|---|
| Category display order | `Category.displayOrder` (global, flat) | `ShoppingList.categoryOrder` (per list) |
| Household association | `HouseholdInfo.householdId` (one per device) | `ShoppingList.householdId` (one per list) |
| List ownership | *(did not exist)* | `ShoppingList.ownerDeviceId` (client cache) / `Household.OwnerDeviceId` (server source of truth) |
| List name | *(did not exist — one implicit device-wide list)* | `ShoppingList.name` / `Household.Name` |
| Member display name | *(did not exist — no way to view members at all)* | `Invite.Label` (set at generation) → `Membership.Label` (copied at redemption); a plain owner-assigned string, not an account/email (research.md §9) |
