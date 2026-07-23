using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.SignalR;

namespace FoodManager.Api.Hubs;

public class ShoppingHub : Hub
{
    public override async Task OnConnectedAsync()
    {
        var householdId = Context.GetHttpContext()?.Request.Query["householdId"];
        if (!string.IsNullOrEmpty(householdId))
        {
            await Groups.AddToGroupAsync(Context.ConnectionId, householdId!);
        }
        await base.OnConnectedAsync();
    }

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        var householdId = Context.GetHttpContext()?.Request.Query["householdId"];
        if (!string.IsNullOrEmpty(householdId))
        {
            await Groups.RemoveFromGroupAsync(Context.ConnectionId, householdId!);
        }
        await base.OnDisconnectedAsync(exception);
    }

    // Called by server-side services to broadcast changes to the single legacy global list
    // (AlexaController/GoogleController — unaffected by List Sharing, research.md §4 non-goal).
    public static Task NotifyItemAdded(IHubContext<ShoppingHub> hub, ShoppingItemDto dto)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemAdded", dto);

    public static Task NotifyItemUpdated(IHubContext<ShoppingHub> hub, ShoppingItemDto dto)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemUpdated", dto);

    public static Task NotifyItemDeleted(IHubContext<ShoppingHub> hub, Guid id)
        => hub.Clients.Group("ShoppingList").SendAsync("ItemDeleted", id);

    public static Task NotifyPurchasedCleared(IHubContext<ShoppingHub> hub)
        => hub.Clients.Group("ShoppingList").SendAsync("PurchasedCleared");

    // Household-scoped overloads (List Sharing) — broadcast only to the given household's group.
    public static Task NotifyItemAdded(IHubContext<ShoppingHub> hub, string householdId, ShoppingItemDto dto)
        => hub.Clients.Group(householdId).SendAsync("ItemAdded", dto);

    public static Task NotifyItemUpdated(IHubContext<ShoppingHub> hub, string householdId, ShoppingItemDto dto)
        => hub.Clients.Group(householdId).SendAsync("ItemUpdated", dto);

    public static Task NotifyItemDeleted(IHubContext<ShoppingHub> hub, string householdId, Guid id)
        => hub.Clients.Group(householdId).SendAsync("ItemDeleted", id);

    // List-level mutations (spec 006) — broadcast only to the given household's group.
    public static Task NotifyListRenamed(IHubContext<ShoppingHub> hub, string householdId, string name)
        => hub.Clients.Group(householdId).SendAsync("ListRenamed", name);

    public static Task NotifyListDeleted(IHubContext<ShoppingHub> hub, string householdId)
        => hub.Clients.Group(householdId).SendAsync("ListDeleted");

    public static Task NotifyMemberRemoved(IHubContext<ShoppingHub> hub, string householdId, string deviceId)
        => hub.Clients.Group(householdId).SendAsync("MemberRemoved", deviceId);
}
