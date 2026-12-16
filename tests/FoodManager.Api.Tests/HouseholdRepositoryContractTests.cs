using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class HouseholdRepositoryContractTests
{
    protected abstract IHouseholdRepository CreateRepository();

    [Fact]
    public async Task CreateAsync_ThenGetByIdAsync_ReturnsSameHousehold()
    {
        var repo = CreateRepository();

        var created = await repo.CreateAsync("Groceries", "device-1");
        var fetched = await repo.GetByIdAsync(created.Id);

        Assert.NotNull(fetched);
        Assert.Equal("Groceries", fetched!.Name);
        Assert.Equal("device-1", fetched.OwnerDeviceId);
    }

    [Fact]
    public async Task GetByIdAsync_UnknownId_ReturnsNull()
    {
        var repo = CreateRepository();

        var result = await repo.GetByIdAsync(Guid.NewGuid());

        Assert.Null(result);
    }

    [Fact]
    public async Task UpdateNameAsync_ChangesName()
    {
        var repo = CreateRepository();
        var household = await repo.CreateAsync("Old Name", "device-1");

        await repo.UpdateNameAsync(household.Id, "New Name");

        var fetched = await repo.GetByIdAsync(household.Id);
        Assert.Equal("New Name", fetched!.Name);
    }

    [Fact]
    public async Task UpdateBadgeAsync_StoresColours_AndNullsClearOptionalOnes()
    {
        var repo = CreateRepository();
        var household = await repo.CreateAsync("Groceries", "device-1");

        await repo.UpdateBadgeAsync(household.Id, "plum", "yellow", "black");
        var fetched = await repo.GetByIdAsync(household.Id);
        Assert.Equal("plum", fetched!.BadgeColor);
        Assert.Equal("yellow", fetched.BadgeTextColor);
        Assert.Equal("black", fetched.BadgeOutlineColor);

        await repo.UpdateBadgeAsync(household.Id, "coral", null, null);
        fetched = await repo.GetByIdAsync(household.Id);
        Assert.Equal("coral", fetched!.BadgeColor);
        Assert.Null(fetched.BadgeTextColor);
        Assert.Null(fetched.BadgeOutlineColor);
        Assert.Equal("Groceries", fetched.Name);
    }

    [Fact]
    public async Task DeleteAsync_RemovesHousehold()
    {
        var repo = CreateRepository();
        var household = await repo.CreateAsync("Groceries", "device-1");

        await repo.DeleteAsync(household.Id);

        Assert.Null(await repo.GetByIdAsync(household.Id));
    }

    [Fact]
    public async Task DeleteAsync_UnknownId_IsIdempotent()
    {
        var repo = CreateRepository();

        var exception = await Record.ExceptionAsync(() => repo.DeleteAsync(Guid.NewGuid()));

        Assert.Null(exception);
    }
}

public sealed class SqliteHouseholdRepositoryContractTests : HouseholdRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IHouseholdRepository CreateRepository() => new SqliteHouseholdRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbHouseholdRepositoryContractTests : HouseholdRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbHouseholdRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IHouseholdRepository CreateRepository() => new DynamoDbHouseholdRepository(_fixture.Provider);
}
