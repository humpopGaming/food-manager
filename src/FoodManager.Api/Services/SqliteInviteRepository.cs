using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteInviteRepository : IInviteRepository
{
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromHours(1);

    private readonly SQLiteAsyncConnection _db;
    private readonly Random _random;
    private bool _initialised;

    public SqliteInviteRepository(string dbPath, Random? random = null)
    {
        _db = new SQLiteAsyncConnection(dbPath);
        _random = random ?? new Random();
    }

    public async Task<Invite> GenerateAsync(Guid householdId, string label, TimeSpan? validFor = null)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + (validFor ?? DefaultValidFor);

        string code;
        while (true)
        {
            code = _random.Next(0, 100000).ToString("D5");
            var collision = await _db.Table<Invite>()
                .Where(i => i.Code == code && i.RedeemedAt == null && i.ExpiresAt > now)
                .FirstOrDefaultAsync();
            if (collision is null) break;
        }

        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            Code = code,
            CreatedAt = now,
            ExpiresAt = expiresAt,
            RedeemedAt = null,
            RedeemedByDeviceId = null,
            Label = label
        };
        await _db.InsertAsync(invite);
        return invite;
    }

    public async Task<InviteRedemptionResult> RedeemAsync(string code, string deviceId)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var rowsAffected = await _db.ExecuteAsync(
            "UPDATE Invite SET RedeemedAt = ?, RedeemedByDeviceId = ? WHERE Code = ? AND RedeemedAt IS NULL AND ExpiresAt > ?",
            now, deviceId, code, now);

        var current = await _db.Table<Invite>()
            .Where(i => i.Code == code)
            .OrderByDescending(i => i.CreatedAt)
            .FirstOrDefaultAsync();

        if (rowsAffected == 1 && current is not null)
            return new InviteRedemptionResult(InviteRedemptionOutcome.Success, current);

        if (current is null)
            return new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null);

        if (current.RedeemedAt is not null)
            return new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, current);

        return new InviteRedemptionResult(InviteRedemptionOutcome.Expired, current);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<Invite>();
        _initialised = true;
    }
}
