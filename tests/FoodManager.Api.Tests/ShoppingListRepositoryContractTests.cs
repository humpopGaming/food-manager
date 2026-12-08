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

    private static readonly Guid Dairy = Guid.Parse("00000000-0001-0001-0001-000000000000");

    private static ShoppingItem VoiceEggs() => new()
    {
        Name = "Eggs", Quantity = 6m, Note = "free range", IsStruck = true,
        CategoryId = IShoppingListRepository.UncategorizedId, Source = ItemSource.Voice
    };

    [Fact]
    public async Task CategoriseVoiceItemAsync_UncategorisedVoiceItem_ChangesOnlyTheCategory()
    {
        var repo = CreateRepository();
        var added = await repo.AddAsync(VoiceEggs());

        await repo.CategoriseVoiceItemAsync(added.Id, "Eggs", Dairy);

        var stored = (await repo.GetAllAsync()).Single();
        Assert.Equal(Dairy, stored.CategoryId);
        Assert.Equal(added with { CategoryId = Dairy, UpdatedAt = stored.UpdatedAt }, stored);
    }

    [Fact]
    public async Task CategoriseVoiceItemAsync_AlreadyCategorisedTypedOrRenamed_ChangesNothing()
    {
        var repo = CreateRepository();
        var chosen = await repo.AddAsync(VoiceEggs() with { CategoryId = Guid.NewGuid() });
        var typed = await repo.AddAsync(VoiceEggs() with { Source = ItemSource.Manual });
        var renamed = await repo.AddAsync(VoiceEggs() with { Name = "Oat milk" });

        foreach (var item in new[] { chosen, typed, renamed })
            await repo.CategoriseVoiceItemAsync(item.Id, "Eggs", Dairy);

        Assert.DoesNotContain(await repo.GetAllAsync(), i => i.CategoryId == Dairy);
    }

    [Fact]
    public async Task CategoriseVoiceItemAsync_DeletedItem_DoesNotBringItBack()
    {
        var repo = CreateRepository();
        var added = await repo.AddAsync(VoiceEggs());
        await repo.DeleteAsync(added.Id);

        await repo.CategoriseVoiceItemAsync(added.Id, "Eggs", Dairy);

        Assert.Empty(await repo.GetAllAsync());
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
