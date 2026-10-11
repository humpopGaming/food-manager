using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteSignInMethodRepository : ISignInMethodRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteSignInMethodRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    /// <summary>Shares an existing connection (used by <see cref="SqliteUserAccountRepository"/>).</summary>
    internal SqliteSignInMethodRepository(SQLiteAsyncConnection connection)
    {
        _db = connection;
    }

    public async Task<SignInMethod?> FindAsync(string provider, string subject)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<SignInMethod>()
            .Where(m => m.Provider == provider && m.Subject == subject)
            .FirstOrDefaultAsync();
    }

    public async Task<IReadOnlyList<SignInMethod>> ListForAccountAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<SignInMethod>()
            .Where(m => m.UserAccountId == userAccountId)
            .OrderBy(m => m.AddedAt)
            .ToListAsync();
    }

    public async Task<AddSignInMethodResult> TryAddAsync(SignInMethod method)
    {
        await EnsureInitialisedAsync();
        try
        {
            await _db.InsertAsync(method);
            return new AddSignInMethodResult(AddSignInMethodOutcome.Added);
        }
        catch (SQLiteException ex) when (ex.Result == SQLite3.Result.Constraint)
        {
            var existing = await FindAsync(method.Provider, method.Subject);
            if (existing is null) throw; // a constraint other than the (Provider, Subject) index
            return existing.UserAccountId == method.UserAccountId
                ? new AddSignInMethodResult(AddSignInMethodOutcome.AlreadyOnThisAccount)
                : new AddSignInMethodResult(AddSignInMethodOutcome.BelongsToOther, existing.UserAccountId);
        }
    }

    public async Task<bool> DeleteAsync(Guid userAccountId, Guid methodId)
    {
        await EnsureInitialisedAsync();
        var rows = await _db.ExecuteAsync(
            "DELETE FROM SignInMethod WHERE Id = ? AND UserAccountId = ?", methodId, userAccountId);
        return rows > 0;
    }

    public async Task<RemoveSignInMethodOutcome> TryRemoveKeepingOneAsync(Guid userAccountId, Guid methodId)
    {
        await EnsureInitialisedAsync();
        // One statement: the "is it the last?" count is evaluated inside the DELETE itself, and
        // RETURNING says whether this very statement deleted the row (the row count of a separate
        // call was not reliable under concurrent removals).
        var deleted = await _db.ExecuteScalarAsync<string?>(
            "DELETE FROM SignInMethod WHERE Id = ? AND UserAccountId = ? " +
            "AND (SELECT COUNT(*) FROM SignInMethod WHERE UserAccountId = ?) > 1 RETURNING Id",
            methodId, userAccountId, userAccountId);
        if (deleted is not null) return RemoveSignInMethodOutcome.Removed;

        var exists = await _db.Table<SignInMethod>().Where(m => m.Id == methodId && m.UserAccountId == userAccountId).CountAsync() > 0;
        return exists ? RemoveSignInMethodOutcome.LastMethod : RemoveSignInMethodOutcome.NotFound;
    }

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM SignInMethod WHERE UserAccountId = ?", userAccountId);
    }

    public async Task ReassignAsync(Guid fromAccountId, Guid toAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE SignInMethod SET UserAccountId = ? WHERE UserAccountId = ?", toAccountId, fromAccountId);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<SignInMethod>();
        _initialised = true;
    }
}
