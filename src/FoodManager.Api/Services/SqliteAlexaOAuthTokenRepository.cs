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

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM AlexaOAuthToken WHERE UserAccountId = ?", userAccountId);
    }

    public async Task BindAlexaUserAsync(Guid tokenId, Guid userAccountId, string alexaUserId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE AlexaOAuthToken SET RevokedAt = ? WHERE AlexaUserId = ? AND Id <> ? AND RevokedAt IS NULL",
            DateTimeOffset.UtcNow, alexaUserId, tokenId);
        await _db.ExecuteAsync("UPDATE AlexaOAuthToken SET AlexaUserId = ? WHERE Id = ?", alexaUserId, tokenId);
    }

    public async Task RevokeForAlexaUserAsync(string alexaUserId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync(
            "UPDATE AlexaOAuthToken SET RevokedAt = ? WHERE AlexaUserId = ? AND RevokedAt IS NULL",
            DateTimeOffset.UtcNow, alexaUserId);
    }

    public async Task<bool> WasEverLinkedAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        var match = await _db.Table<AlexaOAuthToken>()
            .Where(t => t.UserAccountId == userAccountId)
            .FirstOrDefaultAsync();
        return match is not null;
    }

    public async Task<bool> HasActiveTokenAsync(Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        // "Linked" means an un-revoked token row exists — NOT that its access token is currently
        // fresh. Amazon holds the refresh token and only calls /oauth/token (refresh_token grant)
        // lazily, when the user actually speaks to the skill, so the AccessTokenExpiresAt on the
        // row is routinely in the past for a perfectly valid link (it lapses 1h after issue /
        // last use). Gating this on expiry made a real link read as "not connected" an hour after
        // connecting — which surfaced as "you didn't finish connecting" on reconnect and as the
        // link silently disappearing from the drawer. The link is gone only when the row is
        // revoked (Disconnect, or sign-out-and-disconnect); a stale access token is not that.
        var match = await _db.Table<AlexaOAuthToken>()
            .Where(t => t.UserAccountId == userAccountId && t.RevokedAt == null)
            .FirstOrDefaultAsync();
        return match is not null;
    }

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("UPDATE AlexaOAuthToken SET UserAccountId = ? WHERE UserAccountId = ?", toAccountId, fromAccountId);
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
