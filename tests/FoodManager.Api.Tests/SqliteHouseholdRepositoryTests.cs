using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteHouseholdRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteHouseholdRepository _sut;

    public SqliteHouseholdRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteHouseholdRepository(_dbPath);
    }

    public void Dispose()
    {
        // sqlite-net-pcl pools connections per path; a pooled handle may still be open
        // at this point, so deletion is best-effort (the OS temp dir reclaims the rest).
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task CreateAsync_PersistsHouseholdWithStableId()
    {
        var household = await _sut.CreateAsync();

        Assert.NotEqual(Guid.Empty, household.Id);

        var fetched = await _sut.GetByIdAsync(household.Id);
        Assert.NotNull(fetched);
        Assert.Equal(household.Id, fetched!.Id);
    }

    [Fact]
    public async Task GetByIdAsync_UnknownId_ReturnsNull()
    {
        var result = await _sut.GetByIdAsync(Guid.NewGuid());
        Assert.Null(result);
    }

    [Fact]
    public async Task CreateAsync_PersistsAcrossInstances()
    {
        var household = await _sut.CreateAsync();

        var sut2 = new SqliteHouseholdRepository(_dbPath);
        var fetched = await sut2.GetByIdAsync(household.Id);

        Assert.NotNull(fetched);
    }
}
