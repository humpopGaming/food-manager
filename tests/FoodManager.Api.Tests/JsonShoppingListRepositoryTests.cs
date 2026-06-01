using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public class JsonShoppingListRepositoryTests : IDisposable
{
    private readonly string _tempDir;
    private readonly JsonShoppingListRepository _sut;

    public JsonShoppingListRepositoryTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        Directory.CreateDirectory(_tempDir);
        _sut = new JsonShoppingListRepository(_tempDir);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    [Fact]
    public async Task GetAllAsync_EmptyStore_ReturnsEmptyList()
    {
        var result = await _sut.GetAllAsync();
        Assert.Empty(result);
    }

    [Fact]
    public async Task AddAsync_ValidItem_ReturnsItemWithId()
    {
        var item = CreateItem("Milk");

        var added = await _sut.AddAsync(item);

        Assert.NotEqual(Guid.Empty, added.Id);
        Assert.Equal("Milk", added.Name);
    }

    [Fact]
    public async Task AddAsync_ValidItem_PersistsAcrossInstances()
    {
        var item = CreateItem("Bread");
        await _sut.AddAsync(item);

        var sut2 = new JsonShoppingListRepository(_tempDir);
        var all = await sut2.GetAllAsync();

        Assert.Single(all);
        Assert.Equal("Bread", all[0].Name);
    }

    [Fact]
    public async Task UpdateAsync_ExistingItem_UpdatesFields()
    {
        var added = await _sut.AddAsync(CreateItem("Eggs"));
        added = added with { IsPurchased = true, Quantity = 12 };

        var updated = await _sut.UpdateAsync(added);

        Assert.True(updated.IsPurchased);
        Assert.Equal(12, updated.Quantity);
    }

    [Fact]
    public async Task UpdateAsync_NonExistentId_ThrowsKeyNotFoundException()
    {
        var item = CreateItem("Ghost") with { Id = Guid.NewGuid() };
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _sut.UpdateAsync(item));
    }

    [Fact]
    public async Task DeleteAsync_ExistingId_RemovesItem()
    {
        var added = await _sut.AddAsync(CreateItem("Butter"));
        await _sut.DeleteAsync(added.Id);

        var all = await _sut.GetAllAsync();
        Assert.Empty(all);
    }

    [Fact]
    public async Task DeleteAsync_NonExistentId_ThrowsKeyNotFoundException()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _sut.DeleteAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task ClearPurchasedAsync_RemovesOnlyPurchasedItems()
    {
        var a = await _sut.AddAsync(CreateItem("Milk"));
        var b = await _sut.AddAsync(CreateItem("Bread"));
        await _sut.UpdateAsync(a with { IsPurchased = true });

        await _sut.ClearPurchasedAsync();

        var all = await _sut.GetAllAsync();
        Assert.Single(all);
        Assert.Equal("Bread", all[0].Name);
    }

    private static ShoppingItem CreateItem(string name) => new()
    {
        Id = Guid.Empty,
        Name = name,
        CategoryId = Guid.Empty,
        Source = ItemSource.Manual,
        IsPurchased = false,
        CreatedAt = DateTimeOffset.UtcNow,
        UpdatedAt = DateTimeOffset.UtcNow
    };
}
