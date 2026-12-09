using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IShoppingListRepository
{
    Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
    Task<ShoppingItem> AddAsync(ShoppingItem item);
    Task<ShoppingItem> AddWithIdAsync(ShoppingItem item);
    Task<ShoppingItem> UpdateAsync(ShoppingItem item);
    Task DeleteAsync(Guid id);

    static readonly Guid UncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

    /// <summary>Sets the Category of an Item that is still an uncategorised voice Item called
    /// <paramref name="name"/> (#123), changing nothing else. Otherwise, including when it has been
    /// deleted, does nothing. The check and the write are one step, so it can't undo a newer change.</summary>
    Task CategoriseVoiceItemAsync(Guid id, string name, Guid categoryId);
    Task ClearPurchasedAsync();
}
