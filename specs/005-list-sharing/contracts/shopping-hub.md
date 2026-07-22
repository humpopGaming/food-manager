# Contract: `ShoppingHub` (per-household scoping)

Extends the existing `src/FoodManager.Api/Hubs/ShoppingHub.cs` (today: one hard-coded `"ShoppingList"` group, driven only from `AlexaController`/`GoogleController`, no client connects to it). This feature makes the group per-household (FR-009, FR-010) and adds the first actual client (Flutter) connection to it.

## Connecting (client → hub)

The Flutter client connects only once a list is shared (`HouseholdInfo.householdId` is set — never for a local-only list, satisfying FR-006). Household membership is passed at connection time, e.g. as a query-string parameter: `/hubs/shopping?householdId={householdId}&deviceId={deviceId}`.

## `OnConnectedAsync` (server)

```csharp
public override async Task OnConnectedAsync()
{
    var householdId = Context.GetHttpContext()?.Request.Query["householdId"];
    // reject/close the connection if householdId is missing or deviceId isn't a member (research.md §8)
    await Groups.AddToGroupAsync(Context.ConnectionId, householdId!);
    await base.OnConnectedAsync();
}
```

Replaces the current unconditional `AddToGroupAsync(Context.ConnectionId, "ShoppingList")`. `OnDisconnectedAsync` mirrors this, removing from the household's group instead of the fixed one.

## Server → client events (unchanged names, now household-scoped)

| Event | Payload | Fired from |
|---|---|---|
| `ItemAdded` | `ShoppingItemDto` | `POST /households/{id}/items` (contracts/household-sync-api.md) |
| `ItemUpdated` | `ShoppingItemDto` | `PUT /households/{id}/items/{itemId}` |
| `ItemDeleted` | `Guid` (item id) | `DELETE /households/{id}/items/{itemId}` |
| `PurchasedCleared` | *(none)* | Not used by this feature — retained for the existing global-list callers (`AlexaController`/`GoogleController`), which are unaffected (research.md §4 non-goal). |

The four `NotifyXxx` static helpers on `ShoppingHub` gain a `householdId` parameter and call `hub.Clients.Group(householdId)` instead of `hub.Clients.Group("ShoppingList")`.

## Client event handling

On receiving `ItemAdded`/`ItemUpdated`/`ItemDeleted`, the Flutter client applies the change directly to its local `JsonStore`-backed list (bypassing the outbox — these are already-confirmed remote changes, not local mutations awaiting delivery), so the UI reflects other members' edits without a manual refresh (User Story 3).

## Connection lifecycle as a sync trigger

Per research.md §9, the client's `onreconnected`/initial-connect callback is also the primary trigger for `HouseholdSyncService` to flush the outbox — a freshly (re)established hub connection is treated as "connectivity is back" for the purposes of SC-004.
