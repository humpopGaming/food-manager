using System.Text.RegularExpressions;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteInviteRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteInviteRepository _sut;

    public SqliteInviteRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteInviteRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task GenerateAsync_ProducesFiveDigitZeroPaddedNumericCode()
    {
        for (var i = 0; i < 20; i++)
        {
            var invite = await _sut.GenerateAsync(Guid.NewGuid(), "label");
            Assert.Matches(new Regex("^[0-9]{5}$"), invite.Code);
        }
    }

    [Fact]
    public async Task GenerateAsync_PersistsTheOwnerAssignedLabel()
    {
        var invite = await _sut.GenerateAsync(Guid.NewGuid(), "Alex's phone");

        Assert.Equal("Alex's phone", invite.Label);
    }

    [Fact]
    public async Task RedeemAsync_FreshInvite_Succeeds()
    {
        var invite = await _sut.GenerateAsync(Guid.NewGuid(), "label");
        var deviceId = Guid.NewGuid().ToString();

        var result = await _sut.RedeemAsync(invite.Code, deviceId);

        Assert.Equal(InviteRedemptionOutcome.Success, result.Outcome);
        Assert.NotNull(result.Invite);
        Assert.Equal(deviceId, result.Invite!.RedeemedByDeviceId);
        Assert.NotNull(result.Invite.RedeemedAt);
    }

    [Fact]
    public async Task RedeemAsync_AlreadyRedeemedCode_ReturnsAlreadyRedeemed()
    {
        var invite = await _sut.GenerateAsync(Guid.NewGuid(), "label");
        await _sut.RedeemAsync(invite.Code, Guid.NewGuid().ToString());

        var second = await _sut.RedeemAsync(invite.Code, Guid.NewGuid().ToString());

        Assert.Equal(InviteRedemptionOutcome.AlreadyRedeemed, second.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_ExpiredCode_ReturnsExpired()
    {
        var invite = await _sut.GenerateAsync(Guid.NewGuid(), "label", TimeSpan.FromSeconds(-1));

        var result = await _sut.RedeemAsync(invite.Code, Guid.NewGuid().ToString());

        Assert.Equal(InviteRedemptionOutcome.Expired, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_UnknownCode_ReturnsNotFound()
    {
        var result = await _sut.RedeemAsync("99999", Guid.NewGuid().ToString());

        Assert.Equal(InviteRedemptionOutcome.NotFound, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_ConcurrentRedemptionAttempts_OnlyOneSucceeds()
    {
        var invite = await _sut.GenerateAsync(Guid.NewGuid(), "label");

        var attempts = await Task.WhenAll(
            _sut.RedeemAsync(invite.Code, "device-a"),
            _sut.RedeemAsync(invite.Code, "device-b"));

        Assert.Single(attempts, r => r.Outcome == InviteRedemptionOutcome.Success);
        Assert.Single(attempts, r => r.Outcome == InviteRedemptionOutcome.AlreadyRedeemed);
    }

    [Fact]
    public async Task GenerateAsync_CollidingCode_RetriesAndProducesDifferentCode()
    {
        var existing = await _sut.GenerateAsync(Guid.NewGuid(), "label");
        var collidingCode = int.Parse(existing.Code);
        var freeCode = collidingCode == 12345 ? 54321 : 12345;

        var sutWithRiggedRandom = new SqliteInviteRepository(
            _dbPath, new SequenceRandom([collidingCode, freeCode]));

        var invite = await sutWithRiggedRandom.GenerateAsync(Guid.NewGuid(), "label");

        Assert.NotEqual(existing.Code, invite.Code);
        Assert.Equal(freeCode.ToString("D5"), invite.Code);
    }

    private sealed class SequenceRandom : Random
    {
        private readonly Queue<int> _values;
        public SequenceRandom(IEnumerable<int> values) => _values = new Queue<int>(values);
        public override int Next(int minValue, int maxValue) => _values.Dequeue();
    }
}
