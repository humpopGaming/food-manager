using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

/// <summary>Sharing-metadata repository for households — mirrors
/// FoodManager.Shared.Services.SqliteCorrectionService's create-if-missing pattern.</summary>
public class SqliteHouseholdRepository : IHouseholdRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteHouseholdRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<Household> CreateAsync()
    {
        await EnsureInitialisedAsync();
        var household = new Household { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow };
        await _db.InsertAsync(household);
        return household;
    }

    public async Task<Household?> GetByIdAsync(Guid id)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<Household>().Where(h => h.Id == id).FirstOrDefaultAsync();
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<Household>();
        _initialised = true;
    }
}
