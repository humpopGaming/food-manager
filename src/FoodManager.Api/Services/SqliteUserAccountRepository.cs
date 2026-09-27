using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteUserAccountRepository : IUserAccountRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteUserAccountRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name)
    {
        await EnsureInitialisedAsync();

        var existing = await _db.Table<UserAccount>()
            .Where(a => a.GoogleSubject == googleSubject)
            .FirstOrDefaultAsync();

        if (existing is not null)
        {
            existing.Email = email;
            existing.Name = name;
            await _db.UpdateAsync(existing);
            return existing;
        }

        var account = new UserAccount
        {
            Id = Guid.NewGuid(),
            GoogleSubject = googleSubject,
            Email = email,
            Name = name,
            DesignatedHouseholdId = null,
            CreatedAt = DateTimeOffset.UtcNow
        };
        await _db.InsertAsync(account);
        return account;
    }

    public async Task<UserAccount?> GetByIdAsync(Guid id)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<UserAccount>().Where(a => a.Id == id).FirstOrDefaultAsync();
    }

    public async Task SetDesignatedHouseholdAsync(Guid userAccountId, Guid householdId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE UserAccount SET DesignatedHouseholdId = ? WHERE Id = ?",
            householdId, userAccountId);
    }

    public async Task ClearDesignatedHouseholdAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE UserAccount SET DesignatedHouseholdId = NULL WHERE Id = ?",
            userAccountId);
    }

    public async Task DeleteAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM UserAccount WHERE Id = ?", userAccountId);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<UserAccount>();
        _initialised = true;
    }
}
