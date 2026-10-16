using System.Security.Cryptography;
using System.Text;
using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteAppSessionTokenRepository : IAppSessionTokenRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteAppSessionTokenRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<string> IssueAsync(Guid userAccountId, string? deviceId = null)
    {
        await EnsureInitialisedAsync();

        if (!string.IsNullOrEmpty(deviceId))
        {
            await _db.ExecuteAsync(
                "UPDATE AppSessionToken SET RevokedAt = ? WHERE UserAccountId = ? AND DeviceId = ? AND RevokedAt IS NULL",
                DateTimeOffset.UtcNow, userAccountId, deviceId);
        }

        var rawToken = GenerateToken();
        var now = DateTimeOffset.UtcNow;
        var row = new AppSessionToken
        {
            Id = Guid.NewGuid(),
            UserAccountId = userAccountId,
            DeviceId = deviceId,
            TokenHash = Hash(rawToken),
            CreatedAt = now,
            LastSeenAt = now,
            RevokedAt = null
        };
        await _db.InsertAsync(row);
        return rawToken;
    }

    public async Task<Guid?> ResolveAccountAsync(string rawToken)
    {
        await EnsureInitialisedAsync();
        var hash = Hash(rawToken);
        var row = await _db.Table<AppSessionToken>()
            .Where(t => t.TokenHash == hash && t.RevokedAt == null)
            .FirstOrDefaultAsync();
        if (row is null) return null;

        await _db.ExecuteAsync(
            "UPDATE AppSessionToken SET LastSeenAt = ? WHERE Id = ?",
            DateTimeOffset.UtcNow, row.Id);
        return row.UserAccountId;
    }

    public async Task RevokeAsync(string rawToken)
    {
        await EnsureInitialisedAsync();
        var hash = Hash(rawToken);
        await _db.ExecuteAsync(
            "UPDATE AppSessionToken SET RevokedAt = ? WHERE TokenHash = ? AND RevokedAt IS NULL",
            DateTimeOffset.UtcNow, hash);
    }

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM AppSessionToken WHERE UserAccountId = ?", userAccountId);
    }

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("UPDATE AppSessionToken SET UserAccountId = ? WHERE UserAccountId = ?", toAccountId, fromAccountId);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<AppSessionToken>();
        _initialised = true;
    }

    private static string GenerateToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private static string Hash(string rawToken)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(rawToken));
        return Convert.ToHexString(bytes);
    }
}
