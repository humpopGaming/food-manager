# Contract: SignalR Hub

**Hub URL**: `/hubs/shopping`
**Direction**: FoodManager.Api → FoodManager.Mobile (MAUI)
**Protocol**: WebSocket (with long-polling fallback via SignalR)
**NuGet (server)**: `Microsoft.AspNetCore.SignalR` (built into ASP.NET Core)
**NuGet (client)**: `Microsoft.AspNetCore.SignalR.Client`

---

## Hub: ShoppingHub

### Server → Client Messages

These are pushed from the API to all connected MAUI clients after a voice or REST mutation.

| Method Name | Payload Type | Triggered By |
|-------------|-------------|--------------|
| `ItemAdded` | `ShoppingItemDto` | Voice add (Alexa/Google), REST POST |
| `ItemUpdated` | `ShoppingItemDto` | Voice edit, REST PUT |
| `ItemDeleted` | `Guid` (item Id) | Voice delete, REST DELETE |
| `PurchasedCleared` | *(no payload)* | REST POST /clear-purchased |
| `CategoryChanged` | `CategoryDto` | Category add/edit/delete/reorder |

### Client → Server Methods

The MAUI client may invoke these hub methods directly (alternative to REST for real-time flows).

| Method Name | Parameters | Returns | Description |
|-------------|-----------|---------|-------------|
| `SubscribeToList` | *(none)* | `void` | Called on connect; server adds caller to the broadcast group |

---

## Client Connection Setup (MAUI)

```csharp
// SignalRService.cs
public class SignalRService : ISignalRService
{
    private HubConnection? _connection;

    public async Task ConnectAsync(string hubUrl)
    {
        _connection = new HubConnectionBuilder()
            .WithUrl(hubUrl)
            .WithAutomaticReconnect(new[]
            {
                TimeSpan.FromSeconds(2),
                TimeSpan.FromSeconds(5),
                TimeSpan.FromSeconds(10),
                TimeSpan.FromSeconds(30)
            })
            .Build();

        // Register handlers BEFORE starting connection
        _connection.On<ShoppingItemDto>("ItemAdded",    item => ItemAdded?.Invoke(this, item));
        _connection.On<ShoppingItemDto>("ItemUpdated",  item => ItemUpdated?.Invoke(this, item));
        _connection.On<Guid>("ItemDeleted",             id   => ItemDeleted?.Invoke(this, id));
        _connection.On("PurchasedCleared",              ()   => PurchasedCleared?.Invoke(this, EventArgs.Empty));
        _connection.On<CategoryDto>("CategoryChanged",  cat  => CategoryChanged?.Invoke(this, cat));

        await _connection.StartAsync();
    }

    public event EventHandler<ShoppingItemDto>? ItemAdded;
    public event EventHandler<ShoppingItemDto>? ItemUpdated;
    public event EventHandler<Guid>? ItemDeleted;
    public event EventHandler? PurchasedCleared;
    public event EventHandler<CategoryDto>? CategoryChanged;
}
```

---

## Server Hub Definition (API)

```csharp
// ShoppingHub.cs
public class ShoppingHub : Hub
{
    public async Task SubscribeToList()
    {
        await Groups.AddToGroupAsync(Context.ConnectionId, "shopping-list");
    }
}
```

**API push example (from AlexaController after mutation)**:
```csharp
await _hubContext.Clients.Group("shopping-list")
    .SendAsync("ItemAdded", addedItemDto);
```

---

## DTOs (FoodManager.Shared)

```csharp
// ShoppingItemDto.cs
public record ShoppingItemDto(
    Guid Id,
    string Name,
    decimal? Quantity,
    string? Unit,
    Guid CategoryId,
    string CategoryName,
    string Source,
    bool IsPurchased,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt
);

// CategoryDto.cs
public record CategoryDto(
    Guid Id,
    string Name,
    int DisplayOrder,
    bool IsSystemDefault
);
```

---

## Reconnection Behaviour

| Event | MAUI App Behaviour |
|-------|-------------------|
| `Reconnecting` | Show "Reconnecting..." banner in UI |
| `Reconnected` | Hide banner; re-subscribe to group via `SubscribeToList` |
| `Closed` | Show "Connection lost. Changes will sync when online." banner |

**UI thread dispatch**: All `On<T>` handlers must dispatch UI mutations to the main thread:
```csharp
_connection.On<ShoppingItemDto>("ItemAdded", item =>
    MainThread.BeginInvokeOnMainThread(() => _viewModel.AddItem(item)));
```
