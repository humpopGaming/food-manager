using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

public class LocalShoppingListService : IShoppingListService
{
    private const string FileName = "shopping-list.json";

    private readonly SemaphoreSlim _lock = new(1, 1);
    private static readonly JsonSerializerOptions _options = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public async Task<IReadOnlyList<ShoppingItem>> GetAllAsync()
    {
        var store = await ReadAsync();
        return store.Items.AsReadOnly();
    }

    public async Task<ShoppingItem> AddAsync(ShoppingItem item)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var toAdd = item with { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow };
            store.Items.Add(toAdd);
            await WriteAsync(store);
            return toAdd;
        }
        finally { _lock.Release(); }
    }

    public async Task<ShoppingItem> UpdateAsync(ShoppingItem item)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var idx = store.Items.FindIndex(i => i.Id == item.Id);
            if (idx < 0) throw new KeyNotFoundException($"Item {item.Id} not found.");
            var updated = item with { UpdatedAt = DateTimeOffset.UtcNow };
            store.Items[idx] = updated;
            await WriteAsync(store);
            return updated;
        }
        finally { _lock.Release(); }
    }

    public async Task SaveAllAsync(IReadOnlyList<ShoppingItem> items)
    {
        await _lock.WaitAsync();
        try
        {
            await WriteAsync(new ShoppingListStore { Items = items.ToList() });
        }
        finally { _lock.Release(); }
    }

    public async Task DeleteAsync(Guid id)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            if (store.Items.RemoveAll(i => i.Id == id) == 0)
                throw new KeyNotFoundException($"Item {id} not found.");
            await WriteAsync(store);
        }
        finally { _lock.Release(); }
    }

    public async Task ClearPurchasedAsync()
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            store.Items.RemoveAll(i => i.IsPurchased);
            await WriteAsync(store);
        }
        finally { _lock.Release(); }
    }

    private static string FilePath =>
        Path.Combine(FileSystem.AppDataDirectory, FileName);

    private async Task<ShoppingListStore> ReadAsync()
    {
        if (!File.Exists(FilePath))
            return await SeedAsync();

        var json = await File.ReadAllTextAsync(FilePath);
        return JsonSerializer.Deserialize<ShoppingListStore>(json, _options) ?? new ShoppingListStore();
    }

    private static async Task<ShoppingListStore> SeedAsync()
    {
        using var stream = await FileSystem.OpenAppPackageFileAsync(FileName);
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var store = JsonSerializer.Deserialize<ShoppingListStore>(json, _options) ?? new ShoppingListStore();
        await WriteAsync(store);
        return store;
    }

    private static async Task WriteAsync(ShoppingListStore store)
    {
        var json = JsonSerializer.Serialize(store, _options);
        await File.WriteAllTextAsync(FilePath, json);
    }

    private sealed class ShoppingListStore
    {
        public List<ShoppingItem> Items { get; set; } = new();
    }
}
