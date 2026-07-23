using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteMembershipRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteMembershipRepository _sut;

    public SqliteMembershipRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteMembershipRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task CreateAsync_PersistsHouseholdDevicePairAndLabel()
    {
        var householdId = Guid.NewGuid();
        var deviceId = Guid.NewGuid().ToString();

        var membership = await _sut.CreateAsync(householdId, deviceId, "Alex's phone");

        Assert.NotEqual(Guid.Empty, membership.Id);
        Assert.Equal(householdId, membership.HouseholdId);
        Assert.Equal(deviceId, membership.DeviceId);
        Assert.Equal("Alex's phone", membership.Label);
    }

    [Fact]
    public async Task ExistsAsync_KnownPair_ReturnsTrue()
    {
        var householdId = Guid.NewGuid();
        var deviceId = Guid.NewGuid().ToString();
        await _sut.CreateAsync(householdId, deviceId, "label");

        var exists = await _sut.ExistsAsync(householdId, deviceId);

        Assert.True(exists);
    }

    [Fact]
    public async Task ExistsAsync_UnknownPair_ReturnsFalse()
    {
        var exists = await _sut.ExistsAsync(Guid.NewGuid(), Guid.NewGuid().ToString());

        Assert.False(exists);
    }

    [Fact]
    public async Task ExistsAsync_KnownDeviceDifferentHousehold_ReturnsFalse()
    {
        var deviceId = Guid.NewGuid().ToString();
        await _sut.CreateAsync(Guid.NewGuid(), deviceId, "label");

        var exists = await _sut.ExistsAsync(Guid.NewGuid(), deviceId);

        Assert.False(exists);
    }

    [Fact]
    public async Task GetAllForHouseholdAsync_ReturnsEveryMemberOfThatHouseholdOnly()
    {
        var householdId = Guid.NewGuid();
        var otherHouseholdId = Guid.NewGuid();
        await _sut.CreateAsync(householdId, "device-1", "Alex's phone");
        await _sut.CreateAsync(householdId, "device-2", "Sam's tablet");
        await _sut.CreateAsync(otherHouseholdId, "device-3", "Unrelated");

        var members = await _sut.GetAllForHouseholdAsync(householdId);

        Assert.Equal(2, members.Count);
        Assert.Contains(members, m => m.DeviceId == "device-1" && m.Label == "Alex's phone");
        Assert.Contains(members, m => m.DeviceId == "device-2" && m.Label == "Sam's tablet");
    }

    [Fact]
    public async Task DeleteAsync_RemovesOnlyTheTargetedMember()
    {
        var householdId = Guid.NewGuid();
        await _sut.CreateAsync(householdId, "device-1", "Alex's phone");
        await _sut.CreateAsync(householdId, "device-2", "Sam's tablet");

        await _sut.DeleteAsync(householdId, "device-1");

        var members = await _sut.GetAllForHouseholdAsync(householdId);
        Assert.Single(members);
        Assert.Equal("device-2", members[0].DeviceId);
    }

    [Fact]
    public async Task DeleteAsync_AlreadyNotAMember_IsIdempotent()
    {
        var householdId = Guid.NewGuid();

        await _sut.DeleteAsync(householdId, "never-a-member");

        var members = await _sut.GetAllForHouseholdAsync(householdId);
        Assert.Empty(members);
    }
}
