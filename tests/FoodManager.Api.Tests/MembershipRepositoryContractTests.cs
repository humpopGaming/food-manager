using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class MembershipRepositoryContractTests
{
    protected abstract IMembershipRepository CreateRepository();

    [Fact]
    public async Task CreateAsync_ThenExistsAsync_ReturnsTrue()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();

        await repo.CreateAsync(householdId, "device-a", "Alex's phone");

        Assert.True(await repo.ExistsAsync(householdId, "device-a"));
    }

    [Fact]
    public async Task ExistsAsync_UnknownDevice_ReturnsFalse()
    {
        var repo = CreateRepository();

        Assert.False(await repo.ExistsAsync(Guid.NewGuid(), "device-x"));
    }

    [Fact]
    public async Task GetAllForHouseholdAsync_ReturnsAllMembers()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        await repo.CreateAsync(householdId, "device-a", "Alex");
        await repo.CreateAsync(householdId, "device-b", "Bo");
        await repo.CreateAsync(Guid.NewGuid(), "device-c", "Other household");

        var members = await repo.GetAllForHouseholdAsync(householdId);

        Assert.Equal(2, members.Count);
        Assert.Contains(members, m => m.DeviceId == "device-a" && m.Label == "Alex");
        Assert.Contains(members, m => m.DeviceId == "device-b" && m.Label == "Bo");
    }

    [Fact]
    public async Task DeleteAsync_RemovesOnlyThatMember()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        await repo.CreateAsync(householdId, "device-a", "Alex");
        await repo.CreateAsync(householdId, "device-b", "Bo");

        await repo.DeleteAsync(householdId, "device-a");

        Assert.False(await repo.ExistsAsync(householdId, "device-a"));
        Assert.True(await repo.ExistsAsync(householdId, "device-b"));
    }

    [Fact]
    public async Task DeleteAsync_UnknownMember_IsIdempotent()
    {
        var repo = CreateRepository();

        var exception = await Record.ExceptionAsync(() => repo.DeleteAsync(Guid.NewGuid(), "device-x"));

        Assert.Null(exception);
    }
}

public sealed class SqliteMembershipRepositoryContractTests : MembershipRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IMembershipRepository CreateRepository() => new SqliteMembershipRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbMembershipRepositoryContractTests : MembershipRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbMembershipRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IMembershipRepository CreateRepository() => new DynamoDbMembershipRepository(_fixture.Provider);
}
