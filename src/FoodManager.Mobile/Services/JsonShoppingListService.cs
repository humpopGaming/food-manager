using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Services;

/// <summary>
/// Persists the shopping list as JSON in AppDataDirectory.
/// Seeds from the packaged asset on first launch.
/// </summary>
public class JsonShoppingListService : IShoppingListService
{
    private const string FileName = "shopping-list.json";

    private readonly string _filePath;
    private readonly Func<Task<Stream>> _seedStreamFactory;
    private readonly SemaphoreSlim _lock = new(1, 1);

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public JsonShoppingListService(string dataDirectory, Func<Task<Stream>> seedStreamFactory)
    {
        _filePath = Path.Combine(dataDirectory, FileName);
        _seedStreamFactory = seedStreamFactory;
    }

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
            if (store.Items.Any(i => string.Equals(i.Name, item.Name, StringComparison.OrdinalIgnoreCase)))
                throw new DuplicateItemException(item.Name);
            var toAdd = item with
            {
                Id = Guid.NewGuid(),
                CreatedAt = DateTimeOffset.UtcNow,
                UpdatedAt = DateTimeOffset.UtcNow
            };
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

    private async Task<ShoppingListStore> ReadAsync()
    {
        if (!File.Exists(_filePath))
            return await SeedAsync();

        var json = await File.ReadAllTextAsync(_filePath);
        return JsonSerializer.Deserialize<ShoppingListStore>(json, JsonOptions) ?? new();
    }

    private async Task<ShoppingListStore> SeedAsync()
    {
        await using var stream = await _seedStreamFactory();
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var store = JsonSerializer.Deserialize<ShoppingListStore>(json, JsonOptions) ?? new();
        // Persist so subsequent reads use the file
        await WriteAsync(store);
        return store;
    }

    private async Task WriteAsync(ShoppingListStore store)
    {
        var json = JsonSerializer.Serialize(store, JsonOptions);
        await File.WriteAllTextAsync(_filePath, json);
    }

    private sealed class ShoppingListStore
    {
        public List<ShoppingItem> Items { get; set; } = [];
    }
}
