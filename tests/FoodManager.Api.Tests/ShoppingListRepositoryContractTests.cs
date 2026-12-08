using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class ShoppingListRepositoryContractTests
{
    protected abstract IShoppingListRepository CreateRepository();

    [Fact]
    public async Task AddAsync_ThenGetAllAsync_ReturnsTheItem()
    {
        var repo = CreateRepository();
        var categoryId = Guid.NewGuid();

        var added = await repo.AddAsync(new ShoppingItem { Name = "Milk", CategoryId = categoryId });

        var all = await repo.GetAllAsync();
        Assert.Single(all);
        Assert.Equal("Milk", all[0].Name);
        Assert.NotEqual(Guid.Empty, added.Id);
    }

    [Fact]
    public async Task AddWithIdAsync_PreservesClientAssignedId()
    {
        var repo = CreateRepository();
        var clientId = Guid.NewGuid();

        var added = await repo.AddWithIdAsync(new ShoppingItem { Id = clientId, Name = "Bread", CategoryId = Guid.NewGuid() });

        Assert.Equal(clientId, added.Id);
    }

    [Fact]
    public async Task UpdateAsync_ChangesFields()
    {
        var repo = CreateRepository();
        var added = await repo.AddAsync(new ShoppingItem { Name = "Milk", CategoryId = Guid.NewGuid() });

        var updated = await repo.UpdateAsync(added with { Name = "Oat milk", IsPurchased = true });

        Assert.Equal("Oat milk", updated.Name);
        Assert.True(updated.IsPurchased);
    }

    [Fact]
    public async Task UpdateAsync_KeepsTheStoredCreatedAt()
    {
        var repo = CreateRepository();
        var added = await repo.AddAsync(new ShoppingItem { Name = "Eggs", CategoryId = Guid.NewGuid() });

        // The app's update request carries no CreatedAt (HouseholdItemsController.UpdateItem).
        var updated = await repo.UpdateAsync(added with { CreatedAt = default, CategoryId = Guid.NewGuid() });

        Assert.Equal(added.CreatedAt, updated.CreatedAt);
        Assert.Equal(added.CreatedAt, (await repo.GetAllAsync()).Single().CreatedAt);
    }

    [Fact]
    public async Task UpdateAsync_UnknownId_Throws()
    {
        var repo = CreateRepository();

        await Assert.ThrowsAsync<KeyNotFoundException>(() =>
            repo.UpdateAsync(new ShoppingItem { Id = Guid.NewGuid(), Name = "Ghost", CategoryId = Guid.NewGuid() }));
    }

    [Fact]
    public async Task DeleteAsync_RemovesItem()
    {
        var repo = CreateRepository();
        var added = await repo.AddAsync(new ShoppingItem { Name = "Milk", CategoryId = Guid.NewGuid() });

        await repo.DeleteAsync(added.Id);

        Assert.Empty(await repo.GetAllAsync());
    }

    [Fact]
    public async Task DeleteAsync_UnknownId_Throws()
    {
        var repo = CreateRepository();

        await Assert.ThrowsAsync<KeyNotFoundException>(() => repo.DeleteAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task ClearPurchasedAsync_RemovesOnlyPurchasedItems()
    {
        var repo = CreateRepository();
        await repo.AddAsync(new ShoppingItem { Name = "Milk", CategoryId = Guid.NewGuid(), IsPurchased = true });
        await repo.AddAsync(new ShoppingItem { Name = "Bread", CategoryId = Guid.NewGuid(), IsPurchased = false });

        await repo.ClearPurchasedAsync();

        var remaining = await repo.GetAllAsync();
        Assert.Single(remaining);
        Assert.Equal("Bread", remaining[0].Name);
    }
}

public sealed class JsonShoppingListRepositoryContractTests : ShoppingListRepositoryContractTests, IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}");
    protected override IShoppingListRepository CreateRepository() => new JsonShoppingListRepository(_dir);
    public void Dispose() { if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true); }
}

public sealed class DynamoDbShoppingListRepositoryContractTests : ShoppingListRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbShoppingListRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IShoppingListRepository CreateRepository() => new DynamoDbShoppingListRepository(_fixture.Provider, Guid.NewGuid());
}
