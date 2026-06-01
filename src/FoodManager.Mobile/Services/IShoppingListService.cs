using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

public interface IShoppingListService
{
    Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
    Task<ShoppingItem> AddAsync(ShoppingItem item);
    Task<ShoppingItem> UpdateAsync(ShoppingItem item);
    Task DeleteAsync(Guid id);
    Task ClearPurchasedAsync();
}
