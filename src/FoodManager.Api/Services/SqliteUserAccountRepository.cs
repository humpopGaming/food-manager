using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteUserAccountRepository : IUserAccountRepository
{
    private readonly SQLiteAsyncConnection _db;
    private readonly ISignInMethodRepository _methods;
    private bool _initialised;

    /// <param name="signInMethods">The sign-in method store to use. Left out, one is created on this
    /// repository's own connection so account + method writes serialise through one lock; the API
    /// registers that very instance (<see cref="SignInMethods"/>) for <see cref="ISignInMethodRepository"/>,
    /// so there is one store, not two.</param>
    public SqliteUserAccountRepository(string dbPath, ISignInMethodRepository? signInMethods = null)
    {
        _db = new SQLiteAsyncConnection(dbPath);
        _methods = signInMethods ?? new SqliteSignInMethodRepository(_db);
    }

    /// <summary>The sign-in method store this repository resolves identities through.</summary>
    public ISignInMethodRepository SignInMethods => _methods;

    public Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name) =>
        GetOrCreateBySignInAsync(SignInProviders.Google, googleSubject, email, name);

    public async Task<UserAccount> GetOrCreateBySignInAsync(string provider, string subject, string? email, string? name)
    {
        await EnsureInitialisedAsync();

        var method = await _methods.FindAsync(provider, subject);
        if (method is not null)
        {
            var owner = await GetByIdAsync(method.UserAccountId);
            if (owner is not null) return await RefreshProfileAsync(owner, email, name);
            // Orphaned method (its account is gone): drop it and start fresh below.
            await _methods.DeleteAsync(method.UserAccountId, method.Id);
        }

        if (provider == SignInProviders.Google)
        {
            var legacy = await _db.Table<UserAccount>().Where(a => a.GoogleSubject == subject).FirstOrDefaultAsync();
            if (legacy is not null) return await AttachLegacyGoogleAsync(legacy, subject, email, name);
        }

        var account = new UserAccount
        {
            Id = Guid.NewGuid(),
            GoogleSubject = provider == SignInProviders.Google ? subject : null,
            Email = email ?? string.Empty,
            Name = name ?? string.Empty,
            DesignatedHouseholdId = null,
            CreatedAt = DateTimeOffset.UtcNow,
        };
        try
        {
            await _db.InsertAsync(account);
        }
        catch (SQLiteException ex) when (ex.Result == SQLite3.Result.Constraint && provider == SignInProviders.Google)
        {
            // Lost a race to create the same Google account: use the winner's.
            var winner = await _db.Table<UserAccount>().Where(a => a.GoogleSubject == subject).FirstOrDefaultAsync();
            if (winner is null) throw;
            return await AttachLegacyGoogleAsync(winner, subject, email, name);
        }

        var added = await _methods.TryAddAsync(NewMethod(account.Id, provider, subject, email));
        if (added.Outcome == AddSignInMethodOutcome.BelongsToOther && added.OtherAccountId is Guid winnerId)
        {
            // Lost the race on the method: the winner inserted its account before its method.
            await DeleteAsync(account.Id);
            var winner = await GetByIdAsync(winnerId);
            if (winner is not null) return await RefreshProfileAsync(winner, email, name);
            throw new InvalidOperationException("Sign-in method winner's account is missing.");
        }
        return account;
    }

    private async Task<UserAccount> AttachLegacyGoogleAsync(UserAccount account, string subject, string? email, string? name)
    {
        await _methods.TryAddAsync(NewMethod(account.Id, SignInProviders.Google, subject, email ?? account.Email));
        return await RefreshProfileAsync(account, email, name);
    }

    private static SignInMethod NewMethod(Guid accountId, string provider, string subject, string? email) => new()
    {
        Id = Guid.NewGuid(),
        Provider = provider,
        Subject = subject,
        UserAccountId = accountId,
        Email = string.IsNullOrEmpty(email) ? null : email,
        AddedAt = DateTimeOffset.UtcNow,
    };

    private async Task<UserAccount> RefreshProfileAsync(UserAccount account, string? email, string? name)
    {
        var newEmail = string.IsNullOrEmpty(email) ? account.Email : email;
        var newName = string.IsNullOrEmpty(name) ? account.Name : name;
        if (newEmail == account.Email && newName == account.Name) return account;

        account.Email = newEmail;
        account.Name = newName;
        await _db.UpdateAsync(account);
        return account;
    }

    public async Task<UserAccount?> FindByLegacyGoogleSubjectAsync(string googleSubject)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<UserAccount>().Where(a => a.GoogleSubject == googleSubject).FirstOrDefaultAsync();
    }

    public async Task<UserAccount?> GetByIdAsync(Guid id)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<UserAccount>().Where(a => a.Id == id).FirstOrDefaultAsync();
    }

    public async Task SetEmailAsync(Guid userAccountId, string email)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("UPDATE UserAccount SET Email = ? WHERE Id = ?", email, userAccountId);
    }

    public async Task ClearGoogleSubjectAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("UPDATE UserAccount SET GoogleSubject = NULL WHERE Id = ?", userAccountId);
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
