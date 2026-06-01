namespace FoodManager.Mobile.Services;

public interface IAiCategorizationService
{
    Task<string> SuggestCategoryAsync(string itemName);
}
