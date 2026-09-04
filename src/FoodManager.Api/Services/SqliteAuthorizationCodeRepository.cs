using System.Security.Cryptography;
using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteAuthorizationCodeRepository : IAuthorizationCodeRepository
{
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromMinutes(5);

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteAuthorizationCodeRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<AuthorizationCode> GenerateAsync(
        Guid userAccountId, string redirectUri, TimeSpan? validFor = null, string? connectNonce = null)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var code = new AuthorizationCode
        {
            Code = GenerateCode(),
            UserAccountId = userAccountId,
            RedirectUri = redirectUri,
            CreatedAt = now,
            ExpiresAt = now + (validFor ?? DefaultValidFor),
            RedeemedAt = null,
            ConnectNonce = connectNonce
        };
        await _db.InsertAsync(code);
        return code;
    }

    public async Task<AuthorizationCodeRedemptionResult> RedeemAsync(string code)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var rowsAffected = await _db.ExecuteAsync(
            "UPDATE AuthorizationCode SET RedeemedAt = ? WHERE Code = ? AND RedeemedAt IS NULL AND ExpiresAt > ?",
            now, code, now);

        var current = await _db.Table<AuthorizationCode>().Where(c => c.Code == code).FirstOrDefaultAsync();

        if (rowsAffected == 1 && current is not null)
            return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Success, current);

        if (current is null)
            return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.NotFound, null);

        if (current.RedeemedAt is not null)
            return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, current);

        return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Expired, current);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<AuthorizationCode>();
        _initialised = true;
    }

    private static string GenerateCode()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }
}
