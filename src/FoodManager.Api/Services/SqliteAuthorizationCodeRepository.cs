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

    public async Task<AuthorizationCode> GenerateAsync(Guid userAccountId, string redirectUri, TimeSpan? validFor = null)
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
        };
        await _db.InsertAsync(code);
        return code;
    }

    public async Task<AuthorizationCodeRedemptionResult> RedeemAsync(string code)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        AuthorizationCodeRedemptionResult? result = null;

        // A real transaction, not an UPDATE + rowsAffected check: SQLiteAsyncConnection funnels
        // every caller onto one connection and sqlite3_changes() is connection-global, so two
        // concurrent RedeemAsync calls can both read rowsAffected == 0 and both return
        // AlreadyRedeemed. RunInTransactionAsync serialises the read+update as one unit, so
        // exactly one attempt sees RedeemedAt == null and wins. (Same fix as
        // SqliteInviteRepository.RedeemAndCreateMembershipAsync.)
        await _db.RunInTransactionAsync(conn =>
        {
            var current = conn.Table<AuthorizationCode>().Where(c => c.Code == code).FirstOrDefault();
            if (current is null)
            {
                result = new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.NotFound, null);
                return;
            }
            if (current.RedeemedAt is not null)
            {
                result = new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, current);
                return;
            }
            if (current.ExpiresAt <= now)
            {
                result = new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Expired, current);
                return;
            }

            conn.Execute(
                "UPDATE AuthorizationCode SET RedeemedAt = ? WHERE Code = ? AND RedeemedAt IS NULL",
                now, code);
            current.RedeemedAt = now;
            result = new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Success, current);
        });

        return result!;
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
