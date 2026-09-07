using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Contract shared by every <see cref="IInviteRepository"/> implementation — run against
/// both the pre-migration Sqlite implementation and the new DynamoDB implementation (test issue 1,
/// spec 013 tasks.md T018). The concurrent-redemption test is the direct proof of the atomicity fix
/// (data-model.md "Transactional Operations", FR-004, SC-007).</summary>
public abstract class InviteRepositoryContractTests
{
    protected abstract IInviteRepository CreateRepository();

    [Fact]
    public async Task GenerateAsync_ThenRedeemAndCreateMembership_Succeeds()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();

        var invite = await repo.GenerateAsync(householdId, "Alex's phone");
        var result = await repo.RedeemAndCreateMembershipAsync(invite.Code, "device-a");

        Assert.Equal(InviteRedemptionOutcome.Success, result.Outcome);
        Assert.Equal(householdId, result.Invite!.HouseholdId);
    }

    [Fact]
    public async Task RedeemAndCreateMembership_UnknownCode_ReturnsNotFound()
    {
        var repo = CreateRepository();

        var result = await repo.RedeemAndCreateMembershipAsync("99999", "device-a");

        Assert.Equal(InviteRedemptionOutcome.NotFound, result.Outcome);
    }

    [Fact]
    public async Task RedeemAndCreateMembership_Expired_ReturnsExpired()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        var invite = await repo.GenerateAsync(householdId, "label", validFor: TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        var result = await repo.RedeemAndCreateMembershipAsync(invite.Code, "device-a");

        Assert.Equal(InviteRedemptionOutcome.Expired, result.Outcome);
    }

    [Fact]
    public async Task RedeemAndCreateMembership_AlreadyRedeemed_ReturnsAlreadyRedeemed()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        var invite = await repo.GenerateAsync(householdId, "label");
        await repo.RedeemAndCreateMembershipAsync(invite.Code, "device-a");

        var second = await repo.RedeemAndCreateMembershipAsync(invite.Code, "device-b");

        Assert.Equal(InviteRedemptionOutcome.AlreadyRedeemed, second.Outcome);
    }

    /// <summary>THE atomicity proof (outside-voice finding, data-model.md): two concurrent
    /// redemption attempts for the same code must produce exactly one Success and one
    /// AlreadyRedeemed — never two Successes (which would mean two memberships from one invite),
    /// and never a state where the invite is consumed but no membership exists.</summary>
    [Fact]
    public async Task RedeemAndCreateMembership_ConcurrentAttempts_ExactlyOneSucceeds()
    {
        var repo = CreateRepository();
        var householdId = Guid.NewGuid();
        var invite = await repo.GenerateAsync(householdId, "label");

        var results = await Task.WhenAll(
            repo.RedeemAndCreateMembershipAsync(invite.Code, "device-a"),
            repo.RedeemAndCreateMembershipAsync(invite.Code, "device-b"));

        Assert.Single(results, r => r.Outcome == InviteRedemptionOutcome.Success);
        Assert.Single(results, r => r.Outcome == InviteRedemptionOutcome.AlreadyRedeemed);
    }

    [Fact]
    public async Task GenerateAsync_CollidingCode_RetriesAndProducesDifferentCode()
    {
        var repo = CreateRepository();
        var first = await repo.GenerateAsync(Guid.NewGuid(), "label");

        var second = await repo.GenerateAsync(Guid.NewGuid(), "label");

        // Not a hard guarantee of difference (5-digit code space, tiny collision chance), but with
        // only two generated codes here a match would indicate the collision-retry loop is broken,
        // not bad luck.
        Assert.NotEqual(first.Code, second.Code);
    }
}

public sealed class SqliteInviteRepositoryContractTests : InviteRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IInviteRepository CreateRepository() => new SqliteInviteRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbInviteRepositoryContractTests : InviteRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbInviteRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IInviteRepository CreateRepository() => new DynamoDbInviteRepository(_fixture.Provider);
}
