using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class AlexaOAuthTokenRepositoryContractTests
{
    protected abstract IAlexaOAuthTokenRepository CreateRepository();

    [Fact]
    public async Task IssueAsync_ThenFindByAccessTokenAsync_ReturnsToken()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();

        var (accessToken, _, _) = await repo.IssueAsync(userAccountId);

        var found = await repo.FindByAccessTokenAsync(accessToken);
        Assert.NotNull(found);
        Assert.Equal(userAccountId, found!.UserAccountId);
    }

    [Fact]
    public async Task FindByAccessTokenAsync_NeverPersistsPlaintext()
    {
        var repo = CreateRepository();
        var (accessToken, _, _) = await repo.IssueAsync(Guid.NewGuid());

        var found = await repo.FindByAccessTokenAsync(accessToken);

        Assert.NotEqual(accessToken, found!.AccessTokenHash);
    }

    [Fact]
    public async Task IssueAsync_SecondCall_RevokesFirstToken()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();
        var (firstAccess, _, _) = await repo.IssueAsync(userAccountId);

        await repo.IssueAsync(userAccountId);

        Assert.Null(await repo.FindByAccessTokenAsync(firstAccess));
    }

    [Fact]
    public async Task RotateAccessTokenAsync_ValidRefreshToken_IssuesNewAccessToken()
    {
        var repo = CreateRepository();
        var (_, refreshToken, _) = await repo.IssueAsync(Guid.NewGuid());

        var rotated = await repo.RotateAccessTokenAsync(refreshToken);

        Assert.NotNull(rotated);
        var found = await repo.FindByAccessTokenAsync(rotated!.Value.AccessToken);
        Assert.NotNull(found);
    }

    [Fact]
    public async Task RotateAccessTokenAsync_UnknownRefreshToken_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.RotateAccessTokenAsync("unknown-refresh-token"));
    }

    [Fact]
    public async Task RevokeAllForAccountAsync_ThenHasActiveTokenAsync_ReturnsFalse()
    {
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();
        await repo.IssueAsync(userAccountId);

        await repo.RevokeAllForAccountAsync(userAccountId);

        Assert.False(await repo.HasActiveTokenAsync(userAccountId));
    }

    [Fact]
    public async Task WasEverLinkedAsync_IsTrueAfterARevokedLink_AndFalseForAnAccountNeverLinked()
    {
        // A revoked link means Alexa may still hold the skill as linked on its side (our Disconnect
        // cannot unlink it there), so the connect flow must tell the user to re-link in the Alexa app.
        var repo = CreateRepository();
        var linkedThenRevoked = Guid.NewGuid();
        await repo.IssueAsync(linkedThenRevoked);
        await repo.RevokeAllForAccountAsync(linkedThenRevoked);

        Assert.True(await repo.WasEverLinkedAsync(linkedThenRevoked));
        Assert.False(await repo.WasEverLinkedAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task BindAlexaUserAsync_ReLinkingTheSameAlexaUserToAnotherAccount_RevokesTheOldAccountsLink()
    {
        // Alexa keeps one link per Alexa user: linking it to account B ends A's link on Amazon's
        // side, so A must stop reading as linked.
        var repo = CreateRepository();
        var accountA = Guid.NewGuid();
        var accountB = Guid.NewGuid();
        var (accessA, _, _) = await repo.IssueAsync(accountA);
        var tokenA = (await repo.FindByAccessTokenAsync(accessA))!;
        await repo.BindAlexaUserAsync(tokenA.Id, accountA, "alexa-user-1");

        var (accessB, _, _) = await repo.IssueAsync(accountB);
        var tokenB = (await repo.FindByAccessTokenAsync(accessB))!;
        await repo.BindAlexaUserAsync(tokenB.Id, accountB, "alexa-user-1");

        Assert.False(await repo.HasActiveTokenAsync(accountA));
        Assert.True(await repo.HasActiveTokenAsync(accountB));
        Assert.Equal("alexa-user-1", (await repo.FindByAccessTokenAsync(accessB))!.AlexaUserId);
    }

    [Fact]
    public async Task BindAlexaUserAsync_DifferentAlexaUsers_LeavesBothLinked_AndRebindingIsIdempotent()
    {
        var repo = CreateRepository();
        var accountA = Guid.NewGuid();
        var accountB = Guid.NewGuid();
        var (accessA, _, _) = await repo.IssueAsync(accountA);
        var (accessB, _, _) = await repo.IssueAsync(accountB);
        var tokenA = (await repo.FindByAccessTokenAsync(accessA))!;
        var tokenB = (await repo.FindByAccessTokenAsync(accessB))!;

        await repo.BindAlexaUserAsync(tokenA.Id, accountA, "alexa-user-1");
        await repo.BindAlexaUserAsync(tokenB.Id, accountB, "alexa-user-2");
        await repo.BindAlexaUserAsync(tokenA.Id, accountA, "alexa-user-1");

        Assert.True(await repo.HasActiveTokenAsync(accountA));
        Assert.True(await repo.HasActiveTokenAsync(accountB));
    }

    [Fact]
    public async Task RevokeForAlexaUserAsync_RevokesThatAlexaUsersLinkOnly()
    {
        var repo = CreateRepository();
        var accountA = Guid.NewGuid();
        var accountB = Guid.NewGuid();
        var (accessA, _, _) = await repo.IssueAsync(accountA);
        var (accessB, _, _) = await repo.IssueAsync(accountB);
        await repo.BindAlexaUserAsync((await repo.FindByAccessTokenAsync(accessA))!.Id, accountA, "alexa-user-1");
        await repo.BindAlexaUserAsync((await repo.FindByAccessTokenAsync(accessB))!.Id, accountB, "alexa-user-2");

        await repo.RevokeForAlexaUserAsync("alexa-user-1");
        await repo.RevokeForAlexaUserAsync("alexa-user-unknown");

        Assert.False(await repo.HasActiveTokenAsync(accountA));
        Assert.True(await repo.HasActiveTokenAsync(accountB));
    }

    [Fact]
    public async Task HasActiveTokenAsync_IgnoresAccessTokenExpiry()
    {
        // A real link's access token is routinely expired (Amazon refreshes lazily) — HasActiveTokenAsync
        // must still report true as long as the row isn't revoked (see SqliteAlexaOAuthTokenRepository's
        // comment on why this gate exists).
        var repo = CreateRepository();
        var userAccountId = Guid.NewGuid();
        await repo.IssueAsync(userAccountId);

        Assert.True(await repo.HasActiveTokenAsync(userAccountId));
    }

    [Fact]
    public async Task DeleteAllForAccountAsync_RemovesTheLinkForThatAccountOnly()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var otherAccountId = Guid.NewGuid();
        var (access, _, _) = await repo.IssueAsync(accountId);
        var (otherAccess, _, _) = await repo.IssueAsync(otherAccountId);

        await repo.DeleteAllForAccountAsync(accountId);

        Assert.False(await repo.HasActiveTokenAsync(accountId));
        Assert.Null(await repo.FindByAccessTokenAsync(access));
        Assert.True(await repo.HasActiveTokenAsync(otherAccountId));
        Assert.NotNull(await repo.FindByAccessTokenAsync(otherAccess));
    }

    [Fact]
    public async Task ReassignAccountAsync_MovesTheLinkToTheTargetAccount_WithItsTokensStillValid()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        var (access, refresh, _) = await repo.IssueAsync(from);

        await repo.ReassignAccountAsync(from, to);

        Assert.False(await repo.HasActiveTokenAsync(from));
        Assert.True(await repo.HasActiveTokenAsync(to));
        var row = await repo.FindByAccessTokenAsync(access);
        Assert.Equal(to, row!.UserAccountId);
        Assert.NotNull(await repo.RotateAccessTokenAsync(refresh)); // Alexa's refresh token still works
    }

    [Fact]
    public async Task ReassignAccountAsync_IsIdempotent_AndLeavesOtherAccountsAlone()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        var other = Guid.NewGuid();
        await repo.IssueAsync(from);
        await repo.IssueAsync(other);

        await repo.ReassignAccountAsync(from, to);
        await repo.ReassignAccountAsync(from, to);
        await repo.ReassignAccountAsync(Guid.NewGuid(), to);

        Assert.True(await repo.HasActiveTokenAsync(to));
        Assert.True(await repo.HasActiveTokenAsync(other));
        await repo.DeleteAllForAccountAsync(to);
        Assert.False(await repo.HasActiveTokenAsync(to));
    }

    [Fact]
    public async Task DeleteAllForAccountAsync_NothingLinked_IsANoOp()
    {
        var repo = CreateRepository();

        await repo.DeleteAllForAccountAsync(Guid.NewGuid()); // must not throw
    }
}

public sealed class SqliteAlexaOAuthTokenRepositoryContractTests : AlexaOAuthTokenRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IAlexaOAuthTokenRepository CreateRepository() => new SqliteAlexaOAuthTokenRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbAlexaOAuthTokenRepositoryContractTests : AlexaOAuthTokenRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbAlexaOAuthTokenRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IAlexaOAuthTokenRepository CreateRepository() => new DynamoDbAlexaOAuthTokenRepository(_fixture.Provider);
}
