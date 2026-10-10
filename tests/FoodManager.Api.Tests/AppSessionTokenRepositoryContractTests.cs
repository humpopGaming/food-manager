using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class AppSessionTokenRepositoryContractTests
{
    protected abstract IAppSessionTokenRepository CreateRepository();

    [Fact]
    public async Task IssueAsync_ThenResolveAccountAsync_ReturnsUserAccountId()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();

        var token = await repo.IssueAsync(userAccountId);

        Assert.Equal(userAccountId, await repo.ResolveAccountAsync(token));
    }

    [Fact]
    public async Task ReassignAccountAsync_MovesEveryTokenToTheTargetAccount()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        var fromPhone = await repo.IssueAsync(from, "phone");
        var fromTablet = await repo.IssueAsync(from, "tablet");
        var toLaptop = await repo.IssueAsync(to, "laptop");
        var revoked = await repo.IssueAsync(from, "old");
        await repo.RevokeAsync(revoked);

        await repo.ReassignAccountAsync(from, to);

        Assert.Equal(to, await repo.ResolveAccountAsync(fromPhone));
        Assert.Equal(to, await repo.ResolveAccountAsync(fromTablet));
        Assert.Equal(to, await repo.ResolveAccountAsync(toLaptop));
        Assert.Null(await repo.ResolveAccountAsync(revoked)); // still revoked
    }

    [Fact]
    public async Task ReassignAccountAsync_IsIdempotent_AndLeavesOtherAccountsAlone()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        var bystander = Guid.NewGuid();
        var token = await repo.IssueAsync(from, "phone");
        var bystanderToken = await repo.IssueAsync(bystander, "phone");

        await repo.ReassignAccountAsync(from, to);
        await repo.ReassignAccountAsync(from, to); // second run: nothing left to move
        await repo.ReassignAccountAsync(Guid.NewGuid(), to); // unknown source: no-op

        Assert.Equal(to, await repo.ResolveAccountAsync(token));
        Assert.Equal(bystander, await repo.ResolveAccountAsync(bystanderToken));
        // The moved token can still be revoked by itself and deleted with its new account.
        await repo.DeleteAllForAccountAsync(to);
        Assert.Null(await repo.ResolveAccountAsync(token));
    }

    [Fact]
    public async Task ResolveAccountAsync_UnknownToken_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.ResolveAccountAsync("unknown-token"));
    }

    [Fact]
    public async Task RevokeAsync_ThenResolveAccountAsync_ReturnsNull()
    {
        var repo = CreateRepository();
        var token = await repo.IssueAsync(Guid.NewGuid());

        await repo.RevokeAsync(token);

        Assert.Null(await repo.ResolveAccountAsync(token));
    }

    [Fact]
    public async Task IssueAsync_SameDevicePair_RevokesPriorTokenForThatDeviceOnly()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();
        var firstToken = await repo.IssueAsync(userAccountId, "device-a");
        var otherDeviceToken = await repo.IssueAsync(userAccountId, "device-b");

        var secondToken = await repo.IssueAsync(userAccountId, "device-a");

        Assert.Null(await repo.ResolveAccountAsync(firstToken));
        Assert.Equal(userAccountId, await repo.ResolveAccountAsync(secondToken));
        Assert.Equal(userAccountId, await repo.ResolveAccountAsync(otherDeviceToken)); // untouched
    }

    [Fact]
    public async Task IssueAsync_NoDeviceId_DoesNotRevokeAnything()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();
        var firstToken = await repo.IssueAsync(userAccountId);

        await repo.IssueAsync(userAccountId);

        Assert.Equal(userAccountId, await repo.ResolveAccountAsync(firstToken));
    }

    [Fact]
    public async Task DeleteAllForAccountAsync_RemovesEveryTokenForThatAccountOnly()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var otherAccountId = Guid.NewGuid();
        var tokenA = await repo.IssueAsync(accountId, "device-a");
        var tokenB = await repo.IssueAsync(accountId, "device-b");
        var otherToken = await repo.IssueAsync(otherAccountId, "device-a");

        await repo.DeleteAllForAccountAsync(accountId);

        Assert.Null(await repo.ResolveAccountAsync(tokenA));
        Assert.Null(await repo.ResolveAccountAsync(tokenB));
        Assert.Equal(otherAccountId, await repo.ResolveAccountAsync(otherToken));
    }

    [Fact]
    public async Task DeleteAllForAccountAsync_NoTokens_IsANoOp()
    {
        var repo = CreateRepository();

        await repo.DeleteAllForAccountAsync(Guid.NewGuid()); // must not throw
    }
}

public sealed class SqliteAppSessionTokenRepositoryContractTests : AppSessionTokenRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IAppSessionTokenRepository CreateRepository() => new SqliteAppSessionTokenRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbAppSessionTokenRepositoryContractTests : AppSessionTokenRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbAppSessionTokenRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IAppSessionTokenRepository CreateRepository() => new DynamoDbAppSessionTokenRepository(_fixture.Provider);
}
