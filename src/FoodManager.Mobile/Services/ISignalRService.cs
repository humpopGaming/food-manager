using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

public interface ISignalRService
{
    Task ConnectAsync(string hubUrl);
    Task DisconnectAsync();
    bool IsConnected { get; }

    event EventHandler<ShoppingItemDto>? ItemAdded;
    event EventHandler<ShoppingItemDto>? ItemUpdated;
    event EventHandler<Guid>? ItemDeleted;
    event EventHandler? PurchasedCleared;
    event EventHandler<CategoryDto>? CategoryChanged;
    event EventHandler? Reconnecting;
    event EventHandler? Reconnected;
    event EventHandler? Closed;
}
