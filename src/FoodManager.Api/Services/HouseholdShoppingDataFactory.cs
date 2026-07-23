using System.Collections.Concurrent;
using System.Text.Json;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public class HouseholdShoppingDataFactory : IHouseholdShoppingDataFactory
{
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    private readonly string _dataDir;

    // Cached per household (this factory is registered as a singleton) so concurrent requests
    // for the same household share the same repository instance — and therefore its semaphore —
    // which is what actually makes "last write wins by receipt order" (research.md §5) hold. A
    // fresh instance per call would give each request its own independent lock.
    private readonly ConcurrentDictionary<Guid, IShoppingListRepository> _shoppingListRepositories = new();
    private readonly ConcurrentDictionary<Guid, ICategoryRepository> _categoryRepositories = new();

    public HouseholdShoppingDataFactory(string dataDir)
    {
        _dataDir = dataDir;
    }

    public IShoppingListRepository CreateShoppingListRepository(Guid householdId) =>
        _shoppingListRepositories.GetOrAdd(
            householdId,
            id => new JsonShoppingListRepository(HouseholdDataPaths.DirectoryFor(_dataDir, id)));

    public ICategoryRepository CreateCategoryRepository(Guid householdId) =>
        _categoryRepositories.GetOrAdd(
            householdId,
            id => new JsonCategoryRepository(HouseholdDataPaths.DirectoryFor(_dataDir, id)));

    public async Task SeedAsync(Guid householdId, IReadOnlyList<ShoppingItemDto> items, IReadOnlyList<CategoryDto> categories)
    {
        var dir = HouseholdDataPaths.DirectoryFor(_dataDir, householdId);
        Directory.CreateDirectory(dir);

        var now = DateTimeOffset.UtcNow;
        var categoryStore = new
        {
            categories = categories.Select(c => new
            {
                id = c.Id,
                name = c.Name,
                displayOrder = c.DisplayOrder,
                isSystemDefault = c.IsSystemDefault,
                createdAt = now
            })
        };
        await File.WriteAllTextAsync(
            Path.Combine(dir, "categories.json"),
            JsonSerializer.Serialize(categoryStore, JsonOptions));

        var shoppingListRepository = CreateShoppingListRepository(householdId);
        foreach (var dto in items)
        {
            var source = Enum.TryParse<ItemSource>(dto.Source, ignoreCase: true, out var parsed)
                ? parsed
                : ItemSource.Manual;

            await shoppingListRepository.AddWithIdAsync(new ShoppingItem
            {
                Id = dto.Id,
                Name = dto.Name,
                Quantity = dto.Quantity,
                Unit = dto.Unit,
                CategoryId = dto.CategoryId,
                Source = source,
                IsPurchased = dto.IsPurchased,
                CreatedAt = dto.CreatedAt,
                UpdatedAt = dto.UpdatedAt
            });
        }
    }

    public Task DeleteDataAsync(Guid householdId)
    {
        _shoppingListRepositories.TryRemove(householdId, out _);
        _categoryRepositories.TryRemove(householdId, out _);
        var dir = HouseholdDataPaths.DirectoryFor(_dataDir, householdId);
        if (Directory.Exists(dir))
        {
            Directory.Delete(dir, recursive: true);
        }
        return Task.CompletedTask;
    }
}
