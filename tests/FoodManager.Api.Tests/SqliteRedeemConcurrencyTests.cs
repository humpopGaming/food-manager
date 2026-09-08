using FoodManager.Api.Services;
using SQLite;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Stress guard for the SQLite redemption race (commits 8b6b0df / 1b5e862).
///
/// The single-shot concurrency tests can pass by luck — the pre-fix code was only wrong on
/// ~1% of races. These loop enough to catch a regression of that class, and — the point that
/// actually matters — assert the persisted state, not just the returned outcome. Even the
/// buggy code never corrupted the database (the conditional UPDATE ... WHERE RedeemedAt IS NULL
/// is atomic in SQLite); it only mis-reported which caller won. Production is unaffected either
/// way: it uses the DynamoDB repositories, which guard with attribute_not_exists / TransactWriteItems.</summary>
public sealed class SqliteRedeemConcurrencyTests : IDisposable
{
    private const int Iterations = 60;
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-redeem-race-{Guid.NewGuid()}.db");

    [Fact]
    public async Task AuthorizationCode_ConcurrentRedeem_ExactlyOneSuccess_AndOneRedemptionPersisted()
    {
        var repo = new SqliteAuthorizationCodeRepository(_dbPath);

        for (var i = 0; i < Iterations; i++)
        {
            var code = await repo.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/cb");

            var outcomes = await Task.WhenAll(
                repo.RedeemAsync(code.Code), repo.RedeemAsync(code.Code),
                repo.RedeemAsync(code.Code), repo.RedeemAsync(code.Code));

            Assert.Equal(1, outcomes.Count(o => o.Outcome == AuthorizationCodeRedemptionOutcome.Success));
            Assert.Equal(3, outcomes.Count(o => o.Outcome == AuthorizationCodeRedemptionOutcome.AlreadyRedeemed));

            var db = new SQLiteAsyncConnection(_dbPath);
            var row = await db.Table<FoodManager.Shared.Models.AuthorizationCode>().Where(c => c.Code == code.Code).FirstOrDefaultAsync();
            Assert.NotNull(row!.RedeemedAt);
        }
    }

    [Fact]
    public async Task Invite_ConcurrentRedeem_ExactlyOneSuccess_AndOneRedemptionPersisted()
    {
        var repo = new SqliteInviteRepository(_dbPath);

        for (var i = 0; i < Iterations; i++)
        {
            var invite = await repo.GenerateAsync(Guid.NewGuid(), "label");

            var outcomes = await Task.WhenAll(
                repo.RedeemAsync(invite.Code, "device-a"), repo.RedeemAsync(invite.Code, "device-b"),
                repo.RedeemAsync(invite.Code, "device-c"), repo.RedeemAsync(invite.Code, "device-d"));

            Assert.Equal(1, outcomes.Count(o => o.Outcome == InviteRedemptionOutcome.Success));
            Assert.Equal(3, outcomes.Count(o => o.Outcome == InviteRedemptionOutcome.AlreadyRedeemed));

            var db = new SQLiteAsyncConnection(_dbPath);
            var row = await db.Table<FoodManager.Shared.Models.Invite>().Where(x => x.Code == invite.Code).FirstOrDefaultAsync();
            Assert.NotNull(row!.RedeemedAt);
        }
    }

    public void Dispose() { try { File.Delete(_dbPath); } catch (IOException) { } }
}
