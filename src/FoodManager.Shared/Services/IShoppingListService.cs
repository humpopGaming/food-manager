using FoodManager.Shared.Models;

namespace FoodManager.Shared.Services;

public interface IShoppingListService
{
    Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
    Task<ShoppingItem> AddAsync(ShoppingItem item);
    Task<ShoppingItem> UpdateAsync(ShoppingItem item);
    Task SaveAllAsync(IReadOnlyList<ShoppingItem> items);
    Task DeleteAsync(Guid id);
    Task ClearPurchasedAsync();
}
