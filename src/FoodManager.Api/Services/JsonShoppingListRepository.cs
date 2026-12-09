using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public class JsonShoppingListRepository : IShoppingListRepository
{
    private readonly string _filePath;
    private readonly SemaphoreSlim _lock = new(1, 1);
    private static readonly JsonSerializerOptions _options = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public JsonShoppingListRepository(string dataDirectory)
    {
        _filePath = Path.Combine(dataDirectory, "shopping-list.json");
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
            var toAdd = item with { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow };
            store.Items.Add(toAdd);
            await WriteAsync(store);
            return toAdd;
        }
        finally { _lock.Release(); }
    }

    /// <summary>Inserts <paramref name="item"/> under its own <c>Id</c> (never minting a new one),
    /// or overwrites the existing row with that id if one is already present — an upsert. Item ids
    /// are always client-assigned (data-model.md "Id authority"); only the timestamps are
    /// server-assigned here. Used for household-scoped item adds and for re-creating an item a
    /// concurrent delete already removed (the PUT-after-delete case, research.md §10).</summary>
    public async Task<ShoppingItem> AddWithIdAsync(ShoppingItem item)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var now = DateTimeOffset.UtcNow;
            var toAdd = item with { CreatedAt = now, UpdatedAt = now };
            var idx = store.Items.FindIndex(i => i.Id == item.Id);
            if (idx >= 0)
                store.Items[idx] = toAdd;
            else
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

            var updated = item with { CreatedAt = store.Items[idx].CreatedAt, UpdatedAt = DateTimeOffset.UtcNow };
            store.Items[idx] = updated;
            await WriteAsync(store);
            return updated;
        }
        finally { _lock.Release(); }
    }

    public async Task CategoriseVoiceItemAsync(Guid id, string name, Guid categoryId)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var idx = store.Items.FindIndex(i => i.Id == id && i.Source == ItemSource.Voice
                && i.CategoryId == IShoppingListRepository.UncategorizedId && i.Name == name);
            if (idx < 0) return;

            store.Items[idx] = store.Items[idx] with { CategoryId = categoryId, UpdatedAt = DateTimeOffset.UtcNow };
            await WriteAsync(store);
        }
        finally { _lock.Release(); }
    }

    public async Task DeleteAsync(Guid id)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var removed = store.Items.RemoveAll(i => i.Id == id);
            if (removed == 0) throw new KeyNotFoundException($"Item {id} not found.");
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
            return new ShoppingListStore();

        var json = await File.ReadAllTextAsync(_filePath);
        return JsonSerializer.Deserialize<ShoppingListStore>(json, _options) ?? new ShoppingListStore();
    }

    private async Task WriteAsync(ShoppingListStore store)
    {
        var json = JsonSerializer.Serialize(store, _options);
        var dir = Path.GetDirectoryName(_filePath)!;
        if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
        await File.WriteAllTextAsync(_filePath, json);
    }

    private sealed class ShoppingListStore
    {
        public List<ShoppingItem> Items { get; set; } = new();
    }
}
