using System.Security.Cryptography;
using System.Text;
using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteAlexaOAuthTokenRepository : IAlexaOAuthTokenRepository
{
    private static readonly TimeSpan AccessTokenLifetime = TimeSpan.FromHours(1);

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteAlexaOAuthTokenRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<(string AccessToken, string RefreshToken, DateTimeOffset AccessTokenExpiresAt)> IssueAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await RevokeAllForAccountAsync(userAccountId);

        var accessToken = GenerateToken();
        var refreshToken = GenerateToken();
        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + AccessTokenLifetime;

        var row = new AlexaOAuthToken
        {
            Id = Guid.NewGuid(),
            UserAccountId = userAccountId,
            AccessTokenHash = Hash(accessToken),
            RefreshTokenHash = Hash(refreshToken),
            AccessTokenExpiresAt = expiresAt,
            CreatedAt = now,
            RevokedAt = null
        };
        await _db.InsertAsync(row);

        return (accessToken, refreshToken, expiresAt);
    }

    public async Task<AlexaOAuthToken?> FindByAccessTokenAsync(string rawAccessToken)
    {
        await EnsureInitialisedAsync();
        var hash = Hash(rawAccessToken);
        var now = DateTimeOffset.UtcNow;
        return await _db.Table<AlexaOAuthToken>()
            .Where(t => t.AccessTokenHash == hash && t.RevokedAt == null && t.AccessTokenExpiresAt > now)
            .FirstOrDefaultAsync();
    }

    public async Task<(string AccessToken, DateTimeOffset AccessTokenExpiresAt)?> RotateAccessTokenAsync(string rawRefreshToken)
    {
        await EnsureInitialisedAsync();
        var refreshHash = Hash(rawRefreshToken);
        var existing = await _db.Table<AlexaOAuthToken>()
            .Where(t => t.RefreshTokenHash == refreshHash && t.RevokedAt == null)
            .FirstOrDefaultAsync();
        if (existing is null) return null;

        var newAccessToken = GenerateToken();
        var expiresAt = DateTimeOffset.UtcNow + AccessTokenLifetime;
        existing.AccessTokenHash = Hash(newAccessToken);
        existing.AccessTokenExpiresAt = expiresAt;
        await _db.UpdateAsync(existing);

        return (newAccessToken, expiresAt);
    }

    public async Task RevokeAllForAccountAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE AlexaOAuthToken SET RevokedAt = ? WHERE UserAccountId = ? AND RevokedAt IS NULL",
            DateTimeOffset.UtcNow, userAccountId);
    }

    public async Task<bool> HasActiveTokenAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        var now = DateTimeOffset.UtcNow;
        var match = await _db.Table<AlexaOAuthToken>()
            .Where(t => t.UserAccountId == userAccountId && t.RevokedAt == null && t.AccessTokenExpiresAt > now)
            .FirstOrDefaultAsync();
        return match is not null;
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<AlexaOAuthToken>();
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
