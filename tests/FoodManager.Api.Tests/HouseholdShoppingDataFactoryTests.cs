using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Concurrent requests for the same household must serialize through the *same*
/// JsonShoppingListRepository instance (and thus its semaphore) for the last-write-wins
/// guarantee (research.md §4/§5, contracts/household-sync-api.md) to actually hold — a fresh
/// instance per call would give each request its own independent lock, defeating it.</summary>
public class HouseholdShoppingDataFactoryTests : IDisposable
{
    private readonly string _tempDir;
    private readonly HouseholdShoppingDataFactory _sut;

    public HouseholdShoppingDataFactoryTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        _sut = new HouseholdShoppingDataFactory(_tempDir);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    [Fact]
    public void CreateShoppingListRepository_SameHouseholdId_ReturnsSameInstance()
    {
        var householdId = Guid.NewGuid();

        var first = _sut.CreateShoppingListRepository(householdId);
        var second = _sut.CreateShoppingListRepository(householdId);

        Assert.Same(first, second);
    }

    [Fact]
    public void CreateShoppingListRepository_DifferentHouseholdIds_ReturnsDifferentInstances()
    {
        var first = _sut.CreateShoppingListRepository(Guid.NewGuid());
        var second = _sut.CreateShoppingListRepository(Guid.NewGuid());

        Assert.NotSame(first, second);
    }

    [Fact]
    public void CreateCategoryRepository_SameHouseholdId_ReturnsSameInstance()
    {
        var householdId = Guid.NewGuid();

        var first = _sut.CreateCategoryRepository(householdId);
        var second = _sut.CreateCategoryRepository(householdId);

        Assert.Same(first, second);
    }
}
