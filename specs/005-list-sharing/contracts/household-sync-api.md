# Contract: Household-Scoped Mutation Endpoints

New `HouseholdItemsController` (or equivalent) in `FoodManager.Api`, scoped by `householdId`. Mirrors `AlexaController`/`GoogleController`'s existing call pattern into `IShoppingListRepository` (`GetAllAsync`/`AddAsync`/`UpdateAsync`/`DeleteAsync`), but reading/writing the per-household file (data-model.md, research.md §4) instead of the single global one, and broadcasting on the household's `ShoppingHub` group instead of the fixed `"ShoppingList"` group.

Every request requires `deviceId` to have a `Membership` row for `householdId` (research.md §8) — a request from a non-member device is rejected regardless of endpoint.

## `ShoppingItemDto`

`id`, `name`, `quantity`, `unit`, `categoryId`, `categoryName`, `source`, `isPurchased`, `createdAt`, `updatedAt`, `note`, `isStruck`, `checkedAt`. The app replaces its Items with these after a sync, so every response (and the seed snapshot a sharing device sends) carries the whole Item (#127).

## `POST /households/{householdId}/items`

Adds an item (FR-007's `add`).

**Request**: `{ "deviceId": "string", "id": "string (uuid, client-generated)", "name": "string", "quantity": "decimal?", "unit": "string?", "categoryId": "guid", "source": "string", "note": "string?", "isPurchased": "bool", "isStruck": "bool", "checkedAt": "ISO8601?" }`

**Response**: `201 Created` → `ShoppingItemDto` persisted under the client-supplied `id` (never server-generated — the item already exists locally with this id, from `ShoppingListRepository.add()`, before it's ever synced; minting a different id here would desync the client's local copy from the server copy the moment it's added offline), with server-assigned `CreatedAt`, `UpdatedAt` (research.md §5). `403 Forbidden` if `deviceId` is not a member. `404 Not Found` if `householdId` doesn't exist.

**Side effect**: broadcasts `ItemAdded` to the `householdId` `ShoppingHub` group (contracts/shopping-hub.md), scoped so only this household's other members receive it (FR-010).

## `PUT /households/{householdId}/items/{itemId}`

Covers FR-007's `edit`, `purchase`, and `recategorize` — all are field-level updates to the same item (data-model.md, matching the client's existing `update()`/`reassignCategory()` methods).

**Request**: `{ "deviceId": "string", "name": "string", "quantity": "decimal?", "unit": "string?", "categoryId": "guid", "note": "string?", "isPurchased": "bool", "isStruck": "bool", "checkedAt": "ISO8601?" }`

**Response**: `200 OK` → the resulting `ShoppingItemDto` with server-assigned `UpdatedAt` (research.md §5). `403 Forbidden` if not a member. `404 Not Found` only if `householdId` itself doesn't exist — **not** if `itemId` doesn't currently exist (see upsert behavior below).

**Conflict handling (FR-011)**: applied unconditionally — the server always assigns `UpdatedAt = now` and overwrites, then broadcasts the result. Because concurrent requests for the same item are serialized by the per-household repository's existing semaphore (research.md §4), "last one processed" is well-defined and matches last-write-wins by receipt order (research.md §5). The response body is the authoritative post-conflict state; a client that sent a since-superseded edit sees the winning state in the `ItemUpdated` push it receives back, not an error.

**Delete-vs-edit / upsert (FR-011, research.md §10, Clarifications Q2)**: if `itemId` doesn't currently exist — because a concurrent delete was already applied — this call **re-creates** the item under the same `itemId` using the request's fields and a fresh server-assigned `UpdatedAt`, returning `200` exactly as for a normal update. This is the "later edit wins over an earlier delete" half of the extended last-write-wins rule; the server never asks the client to fall back to `POST` for this case.

**Side effect**: broadcasts `ItemUpdated` to the household's group.

## `DELETE /households/{householdId}/items/{itemId}`

FR-007's `delete`.

**Request**: `{ "deviceId": "string" }` (body, since `DELETE` requests here still need to carry the calling device's identity for the membership check).

**Response**: `204 No Content` unconditionally for any `itemId` — whether it currently exists, was already deleted, or never existed at all (the server can't distinguish the latter two, and either way the end state the client wants — item absent — already holds). `403 Forbidden` if not a member. `404 Not Found` only if `householdId` itself doesn't exist. This unconditional idempotency is what makes at-least-once delivery safe (a retried delete after a dropped response must never surface as an error) — see FR-011/research.md §10 for why a delete never needs to "win" over a nonexistent item.

**Side effect**: broadcasts `ItemDeleted` to the household's group.

## `POST /households/{householdId}/items/{itemId}/category`

The app's background categorisation of a voice Item (#123).

**Request**: `{ "deviceId": "string", "name": "string", "categoryId": "guid" }`

**Response**: `204 No Content`. The Category alone is written, and only while the Item exists, is `Source = Voice`, is Uncategorised and still has that `name`; otherwise nothing changes, so a late or repeated request is harmless. `403`/`404` as for the other item endpoints.

## Outbox → endpoint mapping

| `OutboxRecord.type` (data-model.md) | Endpoint |
|---|---|
| `shopping-item-add` | `POST /households/{householdId}/items` (payload's `item.id`, per data-model.md, is sent as the request's `id` field — never regenerated server-side) |
| `shopping-item-update` | `PUT /households/{householdId}/items/{itemId}` |
| `shopping-item-delete` | `DELETE /households/{householdId}/items/{itemId}` |
| `shopping-item-categorise` | `POST /households/{householdId}/items/{itemId}/category` |

`HouseholdSyncService` (client) flushes queued records against these endpoints in queue order, acking (removing from the outbox) only on the matching success status — same at-least-once semantics as 004's `EventsClient`/`ErrorReportingService` flush (contracts precedent: `specs/004-error-logging-outbox/contracts/events-api.md`).
