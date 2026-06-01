namespace FoodManager.Api.Services;

public interface IAiCategorizationService
{
    Task<string> SuggestCategoryAsync(string itemName);
}
