using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class PendingAuthorizationRepositoryContractTests
{
    protected abstract IPendingAuthorizationRepository CreateRepository();

    private const string RedirectUri = "https://pitangui.amazon.com/api/skill/link/vendor-1";

    [Fact]
    public async Task SaveAsync_ThenConsumeAsync_ReturnsTheStashedHandoff()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");

        await repo.SaveAsync(id, RedirectUri, "amazon-state");
        var pending = await repo.ConsumeAsync(id);

        Assert.NotNull(pending);
        Assert.Equal(id, pending!.CorrelationId);
        Assert.Equal(RedirectUri, pending.RedirectUri);
        Assert.Equal("amazon-state", pending.State);
    }

    [Fact]
    public async Task SaveAsync_WithNullState_RoundTripsAsNull()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");

        await repo.SaveAsync(id, RedirectUri, state: null);
        var pending = await repo.ConsumeAsync(id);

        Assert.NotNull(pending);
        Assert.Null(pending!.State);
    }

    [Fact]
    public async Task PeekAsync_ReadsWithoutConsuming()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");
        await repo.SaveAsync(id, RedirectUri, "amazon-state");

        var peeked = await repo.PeekAsync(id);
        var peekedAgain = await repo.PeekAsync(id);
        var consumed = await repo.ConsumeAsync(id);

        Assert.Equal(RedirectUri, peeked!.RedirectUri);
        Assert.Equal("amazon-state", peeked.State);
        Assert.NotNull(peekedAgain);
        Assert.NotNull(consumed);
        Assert.Null(await repo.PeekAsync(id));
    }

    [Fact]
    public async Task PeekAsync_UnknownOrExpired_ReturnsNull()
    {
        var repo = CreateRepository();
        Assert.Null(await repo.PeekAsync(Guid.NewGuid().ToString("N")));

        var id = Guid.NewGuid().ToString("N");
        await repo.SaveAsync(id, RedirectUri, "s", TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        Assert.Null(await repo.PeekAsync(id));
    }

    [Fact]
    public async Task ConsumeAsync_UnknownCorrelationId_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.ConsumeAsync(Guid.NewGuid().ToString("N")));
    }

    [Fact]
    public async Task ConsumeAsync_IsSingleUse()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");
        await repo.SaveAsync(id, RedirectUri, "amazon-state");

        await repo.ConsumeAsync(id);

        Assert.Null(await repo.ConsumeAsync(id));
    }

    [Fact]
    public async Task ConsumeAsync_Expired_ReturnsNull()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");
        await repo.SaveAsync(id, RedirectUri, "amazon-state", ttl: TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        Assert.Null(await repo.ConsumeAsync(id));
    }

    [Fact]
    public async Task ConsumeAsync_ConcurrentCallbacks_AtMostOneSeesTheSession()
    {
        var repo = CreateRepository();
        var id = Guid.NewGuid().ToString("N");
        await repo.SaveAsync(id, RedirectUri, "amazon-state");

        var results = await Task.WhenAll(repo.ConsumeAsync(id), repo.ConsumeAsync(id));

        Assert.Single(results, r => r is not null);
    }
}

public sealed class InMemoryPendingAuthorizationRepositoryContractTests : PendingAuthorizationRepositoryContractTests
{
    protected override IPendingAuthorizationRepository CreateRepository() => new InMemoryPendingAuthorizationRepository();
}

public sealed class DynamoDbPendingAuthorizationRepositoryContractTests
    : PendingAuthorizationRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbPendingAuthorizationRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IPendingAuthorizationRepository CreateRepository() => new DynamoDbPendingAuthorizationRepository(_fixture.Provider);
}
