using FoodManager.Shared.Services;
using Xunit;

namespace FoodManager.Mobile.Tests.Services;

public class SqliteCorrectionServiceTests : IAsyncDisposable
{
    private readonly string _dbPath;
    private readonly SqliteCorrectionService _service;

    public SqliteCorrectionServiceTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"corrections_test_{Guid.NewGuid():N}.db");
        _service = new SqliteCorrectionService(_dbPath);
    }

    [Fact]
    public async Task RecordAsync_InsertsRowWithCorrectFields()
    {
        var itemName = "Milk";
        var originalId = Guid.NewGuid();
        var correctedId = Guid.NewGuid();

        await _service.RecordAsync(itemName, originalId, correctedId);

        var rows = await _service.GetAllAsync();
        Assert.Single(rows);
        var row = rows[0];
        Assert.Equal(itemName, row.ItemName);
        Assert.Equal(originalId, row.OriginalCategoryId);
        Assert.Equal(correctedId, row.CorrectedCategoryId);
        Assert.True(row.Timestamp > DateTimeOffset.UtcNow.AddSeconds(-5));
    }

    [Fact]
    public async Task RecordAsync_MultipleInserts_AllPersisted()
    {
        await _service.RecordAsync("Milk", Guid.NewGuid(), Guid.NewGuid());
        await _service.RecordAsync("Bread", Guid.NewGuid(), Guid.NewGuid());
        await _service.RecordAsync("Chicken", Guid.NewGuid(), Guid.NewGuid());

        var rows = await _service.GetAllAsync();
        Assert.Equal(3, rows.Count);
    }

    public async ValueTask DisposeAsync()
    {
        await _service.DisposeAsync();
        if (File.Exists(_dbPath))
            File.Delete(_dbPath);
    }
}
