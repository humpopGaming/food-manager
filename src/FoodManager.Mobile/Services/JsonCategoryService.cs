using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

/// <summary>
/// Persists categories as JSON in AppDataDirectory.
/// Seeds from the packaged asset on first launch.
/// Enforces system-default guard on DeleteAsync.
/// </summary>
public class JsonCategoryService : ICategoryService
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private const string FileName = "categories.json";

    private readonly string _filePath;
    private readonly Func<Task<Stream>> _seedStreamFactory;
    private readonly IShoppingListService _shoppingListService;
    private readonly SemaphoreSlim _lock = new(1, 1);

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public JsonCategoryService(
        string dataDirectory,
        Func<Task<Stream>> seedStreamFactory,
        IShoppingListService shoppingListService)
    {
        _filePath = Path.Combine(dataDirectory, FileName);
        _seedStreamFactory = seedStreamFactory;
        _shoppingListService = shoppingListService;
    }

    public async Task<IReadOnlyList<Category>> GetAllOrderedAsync()
    {
        var store = await ReadAsync();
        return [.. store.Categories.OrderBy(c => c.DisplayOrder)];
    }

    public async Task<Category> AddAsync(Category category)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var maxOrder = store.Categories.Count == 0 ? 0 : store.Categories.Max(c => c.DisplayOrder) + 1;
            var toAdd = category with
            {
                Id = Guid.NewGuid(),
                DisplayOrder = maxOrder,
                CreatedAt = DateTimeOffset.UtcNow
            };
            store.Categories.Add(toAdd);
            await WriteAsync(store);
            return toAdd;
        }
        finally { _lock.Release(); }
    }

    public async Task<Category> UpdateAsync(Category category)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var idx = store.Categories.FindIndex(c => c.Id == category.Id);
            if (idx < 0) throw new KeyNotFoundException($"Category {category.Id} not found.");
            store.Categories[idx] = category;
            await WriteAsync(store);
            return category;
        }
        finally { _lock.Release(); }
    }

    public async Task DeleteAsync(Guid id)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var category = store.Categories.FirstOrDefault(c => c.Id == id)
                ?? throw new KeyNotFoundException($"Category {id} not found.");

            // T071: Enforce system-default guard
            if (category.IsSystemDefault)
                throw new InvalidOperationException(
                    $"Cannot delete system-default category '{category.Name}'.");

            store.Categories.RemoveAll(c => c.Id == id);
            await WriteAsync(store);

            // T072: Reassign orphaned items to Uncategorized
            await ReassignItemsAsync(id);
        }
        finally { _lock.Release(); }
    }

    public async Task ReorderAsync(IList<Guid> orderedIds)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            for (var i = 0; i < orderedIds.Count; i++)
            {
                var idx = store.Categories.FindIndex(c => c.Id == orderedIds[i]);
                if (idx >= 0)
                    store.Categories[idx] = store.Categories[idx] with { DisplayOrder = i };
            }
            await WriteAsync(store);
        }
        finally { _lock.Release(); }
    }

    // ── Private helpers ───────────────────────────────────────────────────────

    private async Task ReassignItemsAsync(Guid deletedCategoryId)
    {
        var items = await _shoppingListService.GetAllAsync();
        foreach (var item in items.Where(i => i.CategoryId == deletedCategoryId))
        {
            var reassigned = item with { CategoryId = UncategorizedId, UpdatedAt = DateTimeOffset.UtcNow };
            await _shoppingListService.UpdateAsync(reassigned);
        }
    }

    private async Task<CategoryStore> ReadAsync()
    {
        if (!File.Exists(_filePath))
            return await SeedAsync();

        var json = await File.ReadAllTextAsync(_filePath);
        return JsonSerializer.Deserialize<CategoryStore>(json, JsonOptions) ?? new();
    }

    private async Task<CategoryStore> SeedAsync()
    {
        await using var stream = await _seedStreamFactory();
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var store = JsonSerializer.Deserialize<CategoryStore>(json, JsonOptions) ?? new();
        await WriteAsync(store);
        return store;
    }

    private async Task WriteAsync(CategoryStore store)
    {
        var json = JsonSerializer.Serialize(store, JsonOptions);
        await File.WriteAllTextAsync(_filePath, json);
    }

    private sealed class CategoryStore
    {
        public List<Category> Categories { get; set; } = [];
    }
}
