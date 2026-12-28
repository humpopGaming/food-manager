using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class DeviceSecretRepositoryContractTests
{
    protected abstract IDeviceSecretRepository CreateRepository();

    [Fact]
    public async Task GetHashAsync_UnknownDevice_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.GetHashAsync(Guid.NewGuid().ToString()));
    }

    [Fact]
    public async Task TryRegisterAsync_FirstTime_StoresTheHash()
    {
        var repo = CreateRepository();
        var deviceId = Guid.NewGuid().ToString();

        Assert.True(await repo.TryRegisterAsync(deviceId, "hash-a"));
        Assert.Equal("hash-a", await repo.GetHashAsync(deviceId));
    }

    [Fact]
    public async Task TryRegisterAsync_SecondTime_KeepsTheFirstHash()
    {
        var repo = CreateRepository();
        var deviceId = Guid.NewGuid().ToString();
        await repo.TryRegisterAsync(deviceId, "hash-a");

        Assert.False(await repo.TryRegisterAsync(deviceId, "hash-b"));
        Assert.Equal("hash-a", await repo.GetHashAsync(deviceId));
    }

    [Fact]
    public async Task TryRegisterAsync_Concurrent_ExactlyOneWins()
    {
        var repo = CreateRepository();
        var deviceId = Guid.NewGuid().ToString();

        var results = await Task.WhenAll(
            Enumerable.Range(0, 8).Select(i => repo.TryRegisterAsync(deviceId, $"hash-{i}")));

        Assert.Single(results, r => r);
        var winner = Array.IndexOf(results, true);
        Assert.Equal($"hash-{winner}", await repo.GetHashAsync(deviceId));
    }
}

public sealed class SqliteDeviceSecretRepositoryContractTests : DeviceSecretRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"device-secrets-{Guid.NewGuid():N}.db");
    protected override IDeviceSecretRepository CreateRepository() => new SqliteDeviceSecretRepository(_dbPath);
    public void Dispose() { try { File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbDeviceSecretRepositoryContractTests : DeviceSecretRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbDeviceSecretRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IDeviceSecretRepository CreateRepository() => new DynamoDbDeviceSecretRepository(_fixture.Provider);
}
