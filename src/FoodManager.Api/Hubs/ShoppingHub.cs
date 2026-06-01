using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.SignalR;

namespace FoodManager.Api.Hubs;

public class ShoppingHub : Hub
{
    public override async Task OnConnectedAsync()
    {
        await Groups.AddToGroupAsync(Context.ConnectionId, "ShoppingList");
        await base.OnConnectedAsync();
    }

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        await Groups.RemoveFromGroupAsync(Context.ConnectionId, "ShoppingList");
        await base.OnDisconnectedAsync(exception);
    }

    // Called by server-side services to broadcast changes
    public static Task NotifyItemAdded(IHubContext<ShoppingHub> hub, ShoppingItemDto dto)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemAdded", dto);

    public static Task NotifyItemUpdated(IHubContext<ShoppingHub> hub, ShoppingItemDto dto)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemUpdated", dto);

    public static Task NotifyItemDeleted(IHubContext<ShoppingHub> hub, Guid id)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemDeleted", id);

    public static Task NotifyPurchasedCleared(IHubContext<ShoppingHub> hub)
        => hub.Clients.Group("ShoppingList").SendAsync("PurchasedCleared");
}
