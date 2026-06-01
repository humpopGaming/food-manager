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

    public async Task DeleteAsync(Guid id)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            if (store.Categories.RemoveAll(c => c.Id == id) == 0)
                throw new KeyNotFoundException($"Category {id} not found.");
            await WriteAsync(store);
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
        return JsonSerializer.Deserialize<CategoryStore>(json, _options) ?? new CategoryStore();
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
