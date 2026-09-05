using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Read-only contract — categories are seeded once via
/// <see cref="IHouseholdShoppingDataFactory.SeedAsync"/>, never written through
/// <see cref="ICategoryRepository"/> itself, so each concrete test class seeds data through its
/// own write path (JSON file / DynamoDB put) before exercising the read-only interface.</summary>
public abstract class CategoryRepositoryContractTests
{
    protected abstract ICategoryRepository CreateRepository();
    protected abstract Task SeedAsync(Category category);

    [Fact]
    public async Task GetAllAsync_ReturnsSeededCategories()
    {
        await SeedAsync(new Category { Id = Guid.NewGuid(), Name = "Dairy", DisplayOrder = 0 });
        await SeedAsync(new Category { Id = Guid.NewGuid(), Name = "Produce", DisplayOrder = 1 });
        var repo = CreateRepository();

        var all = await repo.GetAllAsync();

        Assert.Equal(2, all.Count);
    }

    [Fact]
    public async Task GetByNameAsync_IsCaseInsensitive()
    {
        await SeedAsync(new Category { Id = Guid.NewGuid(), Name = "Dairy", DisplayOrder = 0 });
        var repo = CreateRepository();

        var found = await repo.GetByNameAsync("dAIRY");

        Assert.NotNull(found);
        Assert.Equal("Dairy", found!.Name);
    }

    [Fact]
    public async Task GetByIdAsync_UnknownId_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.GetByIdAsync(Guid.NewGuid()));
    }
}

public sealed class JsonCategoryRepositoryContractTests : CategoryRepositoryContractTests, IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}");

    protected override ICategoryRepository CreateRepository() => new JsonCategoryRepository(_dir);

    protected override async Task SeedAsync(Category category)
    {
        Directory.CreateDirectory(_dir);
        var path = Path.Combine(_dir, "categories.json");
        var existing = new List<Category>();
        if (File.Exists(path))
        {
            var json = await File.ReadAllTextAsync(path);
            var store = System.Text.Json.JsonSerializer.Deserialize<CategoryStoreShape>(json);
            if (store?.Categories is not null) existing.AddRange(store.Categories);
        }
        existing.Add(category);
        await File.WriteAllTextAsync(path, System.Text.Json.JsonSerializer.Serialize(new CategoryStoreShape { Categories = existing }));
    }

    private sealed class CategoryStoreShape { public List<Category>? Categories { get; set; } }

    public void Dispose() { if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true); }
}

public sealed class DynamoDbCategoryRepositoryContractTests : CategoryRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    private readonly Guid _householdId = Guid.NewGuid();

    public DynamoDbCategoryRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;

    protected override ICategoryRepository CreateRepository() => new DynamoDbCategoryRepository(_fixture.Provider, _householdId);

    protected override async Task SeedAsync(Category category) =>
        await new DynamoDbCategoryRepository(_fixture.Provider, _householdId).PutAsync(category);
}
