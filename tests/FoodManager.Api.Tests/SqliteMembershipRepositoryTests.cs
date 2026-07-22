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
    public async Task CreateAsync_PersistsHouseholdDevicePair()
    {
        var householdId = Guid.NewGuid();
        var deviceId = Guid.NewGuid().ToString();

        var membership = await _sut.CreateAsync(householdId, deviceId);

        Assert.NotEqual(Guid.Empty, membership.Id);
        Assert.Equal(householdId, membership.HouseholdId);
        Assert.Equal(deviceId, membership.DeviceId);
    }

    [Fact]
    public async Task ExistsAsync_KnownPair_ReturnsTrue()
    {
        var householdId = Guid.NewGuid();
        var deviceId = Guid.NewGuid().ToString();
        await _sut.CreateAsync(householdId, deviceId);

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
        await _sut.CreateAsync(Guid.NewGuid(), deviceId);

        var exists = await _sut.ExistsAsync(Guid.NewGuid(), deviceId);

        Assert.False(exists);
    }
}
