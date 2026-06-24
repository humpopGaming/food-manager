using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

public class LocalCategoryService : ICategoryService
{
    private const string FileName = "categories.json";

    private readonly SemaphoreSlim _lock = new(1, 1);
    private static readonly JsonSerializerOptions _options = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public async Task<IReadOnlyList<Category>> GetAllOrderedAsync()
    {
        var store = await ReadAsync();
        return store.Categories.OrderBy(c => c.DisplayOrder).ToList().AsReadOnly();
    }

    public async Task<Category> AddAsync(Category category)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var toAdd = category with { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow };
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

    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    public async Task DeleteAsync(Guid id)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var category = store.Categories.FirstOrDefault(c => c.Id == id)
                ?? throw new KeyNotFoundException($"Category {id} not found.");

            if (category.IsSystemDefault)
                throw new InvalidOperationException(
                    $"Cannot delete system-default category '{category.Name}'.");

            store.Categories.RemoveAll(c => c.Id == id);
            await WriteAsync(store);
        }
        finally { _lock.Release(); }

        await ReassignItemsAsync(id);
    }

    private async Task ReassignItemsAsync(Guid deletedCategoryId)
    {
        var filePath = Path.Combine(FileSystem.AppDataDirectory, "shopping-list.json");
        if (!File.Exists(filePath)) return;

        var json = await File.ReadAllTextAsync(filePath);
        var listStore = JsonSerializer.Deserialize<ShoppingListStore>(json, _options);
        if (listStore is null) return;

        bool changed = false;
        for (var i = 0; i < listStore.Items.Count; i++)
        {
            if (listStore.Items[i].CategoryId == deletedCategoryId)
            {
                listStore.Items[i] = listStore.Items[i] with
                {
                    CategoryId = UncategorizedId,
                    UpdatedAt = DateTimeOffset.UtcNow
                };
                changed = true;
            }
        }

        if (changed)
            await File.WriteAllTextAsync(filePath, JsonSerializer.Serialize(listStore, _options));
    }

    private sealed class ShoppingListStore
    {
        public List<ShoppingItem> Items { get; set; } = new();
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

    private static string FilePath =>
        Path.Combine(FileSystem.AppDataDirectory, FileName);

    private async Task<CategoryStore> ReadAsync()
    {
        if (!File.Exists(FilePath))
            return await SeedAsync();

        var json = await File.ReadAllTextAsync(FilePath);
        return JsonSerializer.Deserialize<CategoryStore>(json, _options) ?? new CategoryStore();
    }

    private static async Task<CategoryStore> SeedAsync()
    {
        using var stream = await FileSystem.OpenAppPackageFileAsync(FileName);
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var store = JsonSerializer.Deserialize<CategoryStore>(json, _options) ?? new CategoryStore();
        await WriteAsync(store);
        return store;
    }

    private static async Task WriteAsync(CategoryStore store)
    {
        var json = JsonSerializer.Serialize(store, _options);
        await File.WriteAllTextAsync(FilePath, json);
    }

    private sealed class CategoryStore
    {
        public List<Category> Categories { get; set; } = new();
    }
}
