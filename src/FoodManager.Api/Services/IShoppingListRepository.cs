using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IShoppingListRepository
{
    Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
    Task<ShoppingItem> AddAsync(ShoppingItem item);
    Task<ShoppingItem> AddWithIdAsync(ShoppingItem item);
    Task<ShoppingItem> UpdateAsync(ShoppingItem item);
    Task DeleteAsync(Guid id);
    Task ClearPurchasedAsync();
}
