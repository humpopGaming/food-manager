namespace FoodManager.Shared.Services;

public interface ICorrectionService
{
    Task RecordAsync(string itemName, Guid originalCategoryId, Guid correctedCategoryId);
}
