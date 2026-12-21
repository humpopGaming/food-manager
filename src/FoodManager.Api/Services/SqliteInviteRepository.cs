using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteInviteRepository : IInviteRepository
{
    /// <summary>Where codes come from: <see cref="InviteCodes.Next"/>, or a fixed sequence in tests.</summary>
    private readonly Func<string> _nextCode;
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromHours(1);

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteInviteRepository(string dbPath, Func<string>? nextCode = null)
    {
        _nextCode = nextCode ?? InviteCodes.Next;
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<Invite> GenerateAsync(Guid householdId, string label, TimeSpan? validFor = null)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + (validFor ?? DefaultValidFor);

        string code;
        while (true)
        {
            code = _nextCode();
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
        await _db.ExecuteAsync(
            "UPDATE Invite SET RedeemedAt = ?, RedeemedByDeviceId = ? WHERE Code = ? AND RedeemedAt IS NULL AND ExpiresAt > ?",
            now, deviceId, code, now);

        var current = await _db.Table<Invite>()
            .Where(i => i.Code == code)
            .OrderByDescending(i => i.CreatedAt)
            .FirstOrDefaultAsync();

        if (current is null)
            return new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null);

        // Decide from the persisted row, not the UPDATE's rowsAffected: SQLiteAsyncConnection
        // serialises all callers onto one connection, and sqlite3_changes() is connection-global
        // and last-statement-scoped, so a concurrent redeem clobbers the count. Whoever's deviceId
        // actually landed in the row is the redeemer — that check is race-proof.
        if (current.RedeemedAt is not null)
            return current.RedeemedByDeviceId == deviceId
                ? new InviteRedemptionResult(InviteRedemptionOutcome.Success, current)
                : new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, current);

        return new InviteRedemptionResult(InviteRedemptionOutcome.Expired, current);
    }

    /// <summary>Same atomicity guarantee as <see cref="DynamoDbInviteRepository"/>'s
    /// TransactWriteItems version (spec 013 data-model.md), implemented here via a real SQLite
    /// transaction spanning both the Invite update and the Membership insert — this ALSO fixes a
    /// pre-existing gap in the current production system, where the controller called
    /// <see cref="RedeemAsync"/> and <c>IMembershipRepository.CreateAsync</c> as two separate,
    /// unrelated connections/transactions with no shared atomicity (verified while building the
    /// AWS migration's contract tests — see specs/013-aws-infra-migration/data-model.md).</summary>
    public async Task<InviteRedemptionResult> RedeemAndCreateMembershipAsync(string code, string deviceId)
    {
        await EnsureInitialisedAsync();
        await _db.CreateTableAsync<Membership>();

        var now = DateTimeOffset.UtcNow;
        InviteRedemptionResult? result = null;

        await _db.RunInTransactionAsync(conn =>
        {
            var current = conn.Table<Invite>().Where(i => i.Code == code).OrderByDescending(i => i.CreatedAt).FirstOrDefault();
            if (current is null)
            {
                result = new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null);
                return;
            }
            if (current.RedeemedAt is not null)
            {
                result = new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, current);
                return;
            }
            if (current.ExpiresAt <= now)
            {
                result = new InviteRedemptionResult(InviteRedemptionOutcome.Expired, current);
                return;
            }

            conn.Execute(
                "UPDATE Invite SET RedeemedAt = ?, RedeemedByDeviceId = ? WHERE Code = ? AND RedeemedAt IS NULL",
                now, deviceId, code);

            conn.Insert(new Membership
            {
                Id = Guid.NewGuid(),
                HouseholdId = current.HouseholdId,
                DeviceId = deviceId,
                Label = current.Label,
                JoinedAt = now,
            });

            current.RedeemedAt = now;
            current.RedeemedByDeviceId = deviceId;
            result = new InviteRedemptionResult(InviteRedemptionOutcome.Success, current);
        });

        return result!;
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<Invite>();
        _initialised = true;
    }
}
