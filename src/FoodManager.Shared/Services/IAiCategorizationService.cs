using FoodManager.Shared.Models;

namespace FoodManager.Shared.Services;

public interface IAiCategorizationService
{
    Task<Guid> SuggestCategoryAsync(string itemName, IReadOnlyList<Category> categories);
}
