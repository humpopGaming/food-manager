using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;

namespace FoodManager.Api.Controllers;

/// <summary>Builds the snapshot a device receives when it gains access to an existing household —
/// by redeeming an invite, or by claiming the account's voice list (spec 031). One place, so the
/// two paths can never describe a list differently.</summary>
internal static class HouseholdSnapshot
{
    public static async Task<RedeemInviteResponse> BuildAsync(
        IHouseholdShoppingDataFactory dataFactory,
        Guid householdId,
        string name,
        string ownerDeviceId)
    {
        var items = await dataFactory.CreateShoppingListRepository(householdId).GetAllAsync();
        var categories = await dataFactory.CreateCategoryRepository(householdId).GetAllAsync();
        var categoryNamesById = categories.ToDictionary(c => c.Id, c => c.Name);

        var itemDtos = items
            .Select(i => new ShoppingItemDto(
                i.Id, i.Name, i.Quantity, i.Unit, i.CategoryId,
                categoryNamesById.GetValueOrDefault(i.CategoryId, string.Empty),
                i.Source.ToString(), i.IsPurchased, i.CreatedAt, i.UpdatedAt))
            .ToList();
        var categoryDtos = categories
            .Select(c => new CategoryDto(c.Id, c.Name, c.DisplayOrder, c.IsSystemDefault))
            .ToList();

        return new RedeemInviteResponse(householdId, name, ownerDeviceId, itemDtos, categoryDtos);
    }
}
