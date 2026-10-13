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
    public async Task RekeyAsync_MovesTheMemberToTheNewKey_KeepingLabelAndJoinTime()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        var created = await repo.CreateAsync(householdId, "google:sub-1", "Alex");

        await repo.RekeyAsync(householdId, "google:sub-1", "account:abc");

        Assert.False(await repo.ExistsAsync(householdId, "google:sub-1"));
        Assert.True(await repo.ExistsAsync(householdId, "account:abc"));
        var member = Assert.Single(await repo.GetAllForHouseholdAsync(householdId));
        Assert.Equal("account:abc", member.DeviceId);
        Assert.Equal("Alex", member.Label);
        Assert.Equal(created.JoinedAt.ToUnixTimeSeconds(), member.JoinedAt.ToUnixTimeSeconds());
    }

    [Fact]
    public async Task RekeyAsync_IsIdempotent_AndLeavesOtherMembersAndHouseholdsAlone()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        var other = Guid.NewGuid();
        await repo.CreateAsync(householdId, "google:sub-1", "Alex");
        await repo.CreateAsync(householdId, "device-b", "Bo");
        await repo.CreateAsync(other, "google:sub-1", "Alex elsewhere");

        await repo.RekeyAsync(householdId, "google:sub-1", "account:abc");
        await repo.RekeyAsync(householdId, "google:sub-1", "account:abc"); // already moved
        await repo.RekeyAsync(householdId, "google:nobody", "account:xyz"); // nothing to move

        Assert.Equal(2, (await repo.GetAllForHouseholdAsync(householdId)).Count);
        Assert.True(await repo.ExistsAsync(householdId, "device-b"));
        Assert.True(await repo.ExistsAsync(other, "google:sub-1"));
        Assert.False(await repo.ExistsAsync(householdId, "account:xyz"));
    }

    [Fact]
    public async Task RekeyAsync_WhenTheNewKeyAlreadyExists_JustDropsTheOldRow()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        await repo.CreateAsync(householdId, "google:sub-1", "Old label");
        await repo.CreateAsync(householdId, "account:abc", "Kept label");

        await repo.RekeyAsync(householdId, "google:sub-1", "account:abc");

        var member = Assert.Single(await repo.GetAllForHouseholdAsync(householdId));
        Assert.Equal("Kept label", member.Label);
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
