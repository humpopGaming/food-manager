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

    public async Task<Household> CreateAsync(string name, string ownerDeviceId)
    {
        await EnsureInitialisedAsync();
        var household = new Household
        {
            Id = Guid.NewGuid(),
            CreatedAt = DateTimeOffset.UtcNow,
            Name = name,
            OwnerDeviceId = ownerDeviceId
        };
        await _db.InsertAsync(household);
        return household;
    }

    public async Task<Household?> GetByIdAsync(Guid id)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<Household>().Where(h => h.Id == id).FirstOrDefaultAsync();
    }

    public async Task UpdateNameAsync(Guid id, string name)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("UPDATE Household SET Name = ? WHERE Id = ?", name, id);
    }

    public async Task UpdateBadgeAsync(Guid id, string color, string? textColor, string? outlineColor)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE Household SET BadgeColor = ?, BadgeTextColor = ?, BadgeOutlineColor = ? WHERE Id = ?",
            color, textColor, outlineColor, id);
    }

    public async Task DeleteAsync(Guid id)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM Household WHERE Id = ?", id);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<Household>();
        _initialised = true;
    }
}
