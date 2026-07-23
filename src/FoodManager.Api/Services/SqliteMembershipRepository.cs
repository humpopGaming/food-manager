using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteMembershipRepository : IMembershipRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteMembershipRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<Membership> CreateAsync(Guid householdId, string deviceId, string label)
    {
        await EnsureInitialisedAsync();
        var membership = new Membership
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            DeviceId = deviceId,
            JoinedAt = DateTimeOffset.UtcNow,
            Label = label
        };
        await _db.InsertAsync(membership);
        return membership;
    }

    public async Task<bool> ExistsAsync(Guid householdId, string deviceId)
    {
        await EnsureInitialisedAsync();
        var match = await _db.Table<Membership>()
            .Where(m => m.HouseholdId == householdId && m.DeviceId == deviceId)
            .FirstOrDefaultAsync();
        return match is not null;
    }

    public async Task<IReadOnlyList<Membership>> GetAllForHouseholdAsync(Guid householdId)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<Membership>().Where(m => m.HouseholdId == householdId).ToListAsync();
    }

    public async Task DeleteAsync(Guid householdId, string deviceId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "DELETE FROM Membership WHERE HouseholdId = ? AND DeviceId = ?",
            householdId, deviceId);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<Membership>();
        _initialised = true;
    }
}
