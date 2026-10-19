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
    public async Task SetOwnerAsync_ChangesOnlyTheOwner()
    {
        var repo = CreateRepository();
        var household = await repo.CreateAsync("Groceries", "device-1");

        await repo.SetOwnerAsync(household.Id, "device-2");

        var fetched = await repo.GetByIdAsync(household.Id);
        Assert.Equal("device-2", fetched!.OwnerDeviceId);
        Assert.Equal("Groceries", fetched.Name);
        Assert.Equal(household.Id, fetched.Id);
    }

    [Fact]
    public async Task SetOwnerAsync_Repeated_IsIdempotent()
    {
        var repo = CreateRepository();
        var household = await repo.CreateAsync("Groceries", "device-1");

        await repo.SetOwnerAsync(household.Id, "device-2");
        var exception = await Record.ExceptionAsync(() => repo.SetOwnerAsync(household.Id, "device-2"));

        Assert.Null(exception);
        Assert.Equal("device-2", (await repo.GetByIdAsync(household.Id))!.OwnerDeviceId);
    }

    [Fact]
    public async Task SetOwnerAsync_UnknownId_DoesNothingAndCreatesNothing()
    {
        var repo = CreateRepository();
        var unknown = Guid.NewGuid();

        var exception = await Record.ExceptionAsync(() => repo.SetOwnerAsync(unknown, "device-2"));

        Assert.Null(exception);
        Assert.Null(await repo.GetByIdAsync(unknown));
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
