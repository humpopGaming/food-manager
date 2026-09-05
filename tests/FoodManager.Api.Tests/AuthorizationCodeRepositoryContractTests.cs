using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class AuthorizationCodeRepositoryContractTests
{
    protected abstract IAuthorizationCodeRepository CreateRepository();

    [Fact]
    public async Task GenerateAsync_ThenRedeemAsync_Succeeds()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();

        var code = await repo.GenerateAsync(userAccountId, "https://pitangui.amazon.com/callback");
        var result = await repo.RedeemAsync(code.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.Success, result.Outcome);
        Assert.Equal(userAccountId, result.Code!.UserAccountId);
    }

    [Fact]
    public async Task RedeemAsync_UnknownCode_ReturnsNotFound()
    {
        var repo = CreateRepository();

        var result = await repo.RedeemAsync("unknown-code");

        Assert.Equal(AuthorizationCodeRedemptionOutcome.NotFound, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_AlreadyRedeemed_ReturnsAlreadyRedeemed()
    {
        var repo = CreateRepository();
        var code = await repo.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback");
        await repo.RedeemAsync(code.Code);

        var second = await repo.RedeemAsync(code.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, second.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_Expired_ReturnsExpired()
    {
        var repo = CreateRepository();
        var code = await repo.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback", validFor: TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        var result = await repo.RedeemAsync(code.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.Expired, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_ConcurrentAttempts_ExactlyOneSucceeds()
    {
        var repo = CreateRepository();
        var code = await repo.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback");

        var results = await Task.WhenAll(repo.RedeemAsync(code.Code), repo.RedeemAsync(code.Code));

        Assert.Single(results, r => r.Outcome == AuthorizationCodeRedemptionOutcome.Success);
        Assert.Single(results, r => r.Outcome == AuthorizationCodeRedemptionOutcome.AlreadyRedeemed);
    }
}

public sealed class SqliteAuthorizationCodeRepositoryContractTests : AuthorizationCodeRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IAuthorizationCodeRepository CreateRepository() => new SqliteAuthorizationCodeRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbAuthorizationCodeRepositoryContractTests : AuthorizationCodeRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbAuthorizationCodeRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IAuthorizationCodeRepository CreateRepository() => new DynamoDbAuthorizationCodeRepository(_fixture.Provider);
}
