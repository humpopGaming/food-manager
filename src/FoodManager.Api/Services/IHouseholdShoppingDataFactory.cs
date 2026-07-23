using FoodManager.Shared.Dtos;

namespace FoodManager.Api.Services;

/// <summary>Constructs the per-household <see cref="IShoppingListRepository"/>/<see cref="ICategoryRepository"/>
/// instances (research.md §4) and seeds a newly-created household's JSON files from a share-time
/// snapshot (contracts/household-invites-api.md). Exists as a seam so controllers can be unit
/// tested against a mock instead of real file I/O, matching this project's existing
/// fully-mocked controller test style.</summary>
public interface IHouseholdShoppingDataFactory
{
    IShoppingListRepository CreateShoppingListRepository(Guid householdId);
    ICategoryRepository CreateCategoryRepository(Guid householdId);

    /// <summary>Seeds a freshly-created household's shopping-list/category JSON files from the
    /// sharing device's current local state, preserving each item's already-existing client id
    /// (data-model.md "Id authority"). Only called once, at the moment a list is first shared.</summary>
    Task SeedAsync(Guid householdId, IReadOnlyList<ShoppingItemDto> items, IReadOnlyList<CategoryDto> categories);

    /// <summary>Deletes a household's entire data directory (spec 006, FR-022) — called when its
    /// owner deletes the shared list. Idempotent — no error if the directory is already gone.</summary>
    Task DeleteDataAsync(Guid householdId);
}
