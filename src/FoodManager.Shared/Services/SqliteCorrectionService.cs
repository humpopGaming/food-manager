using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Shared.Services;

public sealed class SqliteCorrectionService : ICorrectionService, IAsyncDisposable
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteCorrectionService(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task RecordAsync(string itemName, Guid originalCategoryId, Guid correctedCategoryId)
    {
        await EnsureInitialisedAsync();
        await _db.InsertAsync(new CategoryCorrection
        {
            ItemName = itemName,
            OriginalCategoryId = originalCategoryId,
            CorrectedCategoryId = correctedCategoryId,
            Timestamp = DateTimeOffset.UtcNow,
        });
    }

    public async Task<List<CategoryCorrection>> GetAllAsync()
    {
        await EnsureInitialisedAsync();
        return await _db.Table<CategoryCorrection>().ToListAsync();
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<CategoryCorrection>();
        _initialised = true;
    }

    public async ValueTask DisposeAsync() => await _db.CloseAsync();
}
