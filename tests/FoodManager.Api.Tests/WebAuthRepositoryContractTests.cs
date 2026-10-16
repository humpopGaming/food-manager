using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class WebAuthRepositoryContractTests
{
    protected abstract IWebAuthRepository CreateRepository();

    // ── web state ───────────────────────────────────────────────────────────

    [Fact]
    public async Task State_RoundTripsOnce_ThenIsGone()
    {
        var repo = CreateRepository();
        var state = new WebAuthState("app", "challenge-1", null);

        var value = await repo.SaveStateAsync(state);
        var first = await repo.ConsumeStateAsync(value);
        var second = await repo.ConsumeStateAsync(value);

        Assert.Equal(state, first);
        Assert.Null(second);
    }

    [Fact]
    public async Task State_AlexaPurposeKeepsTheCorrelationId()
    {
        var repo = CreateRepository();

        var value = await repo.SaveStateAsync(new WebAuthState("alexa", null, "corr-9"));

        var read = await repo.ConsumeStateAsync(value);
        Assert.Equal("alexa", read!.Purpose);
        Assert.Equal("corr-9", read.AlexaCorrelationId);
        Assert.Null(read.CodeChallenge);
    }

    [Fact]
    public async Task State_UnknownOrExpired_IsNull()
    {
        var repo = CreateRepository();
        Assert.Null(await repo.ConsumeStateAsync("never-issued"));

        var value = await repo.SaveStateAsync(new WebAuthState("app", "c", null), TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        Assert.Null(await repo.ConsumeStateAsync(value));
    }

    [Fact]
    public async Task State_ValuesAreRandomAndUnguessable()
    {
        var repo = CreateRepository();

        var a = await repo.SaveStateAsync(new WebAuthState("app", "c", null));
        var b = await repo.SaveStateAsync(new WebAuthState("app", "c", null));

        Assert.NotEqual(a, b);
        Assert.True(a.Length >= 40);
    }

    // ── handoffs ────────────────────────────────────────────────────────────

    [Fact]
    public async Task Handoff_RoundTripsOnce_ThenIsGone()
    {
        var repo = CreateRepository();
        var handoff = new WebAuthHandoff("amazon", "amzn-1", "a@example.com", "Amy", "challenge-1");

        var value = await repo.SaveHandoffAsync(handoff);
        var first = await repo.ConsumeHandoffAsync(value);
        var second = await repo.ConsumeHandoffAsync(value);

        Assert.Equal(handoff, first);
        Assert.Null(second);
    }

    [Fact]
    public async Task Handoff_OptionalFieldsMayBeAbsent()
    {
        var repo = CreateRepository();

        var value = await repo.SaveHandoffAsync(new WebAuthHandoff("microsoft", "ms-1", null, null, "c"));

        var read = await repo.ConsumeHandoffAsync(value);
        Assert.Null(read!.Email);
        Assert.Null(read.Name);
    }

    [Fact]
    public async Task Handoff_ConsumedExactlyOnceUnderConcurrency()
    {
        var repo = CreateRepository();
        var value = await repo.SaveHandoffAsync(new WebAuthHandoff("amazon", "amzn-2", null, null, "c"));

        var results = await Task.WhenAll(Enumerable.Range(0, 6).Select(_ => repo.ConsumeHandoffAsync(value)));

        Assert.Equal(1, results.Count(r => r is not null));
    }

    [Fact]
    public async Task Handoff_ExpiresAfterItsTtl()
    {
        var repo = CreateRepository();
        var value = await repo.SaveHandoffAsync(new WebAuthHandoff("amazon", "amzn-3", null, null, "c"), TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        Assert.Null(await repo.ConsumeHandoffAsync(value));
    }

    // ── merge tickets ───────────────────────────────────────────────────────

    [Fact]
    public async Task MergeTicket_RoundTripsOnce_ThenIsGone()
    {
        var repo = CreateRepository();
        var ticket = new MergeTicket(Guid.NewGuid(), Guid.NewGuid());

        var value = await repo.SaveMergeTicketAsync(ticket);
        var first = await repo.ConsumeMergeTicketAsync(value);
        var second = await repo.ConsumeMergeTicketAsync(value);

        Assert.Equal(ticket, first);
        Assert.Null(second);
    }

    [Fact]
    public async Task MergeTicket_ExpiresAfterItsTtl()
    {
        var repo = CreateRepository();
        var value = await repo.SaveMergeTicketAsync(new MergeTicket(Guid.NewGuid(), Guid.NewGuid()), TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        Assert.Null(await repo.ConsumeMergeTicketAsync(value));
    }

    [Fact]
    public async Task KindsAreSeparate_AHandoffValueIsNotAStateOrATicket()
    {
        var repo = CreateRepository();
        var handoff = await repo.SaveHandoffAsync(new WebAuthHandoff("amazon", "amzn-4", null, null, "c"));

        Assert.Null(await repo.ConsumeStateAsync(handoff));
        Assert.Null(await repo.ConsumeMergeTicketAsync(handoff));
        Assert.NotNull(await repo.ConsumeHandoffAsync(handoff));
    }
}

public sealed class SqliteWebAuthRepositoryContractTests : WebAuthRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-webauth-{Guid.NewGuid()}.db");
    protected override IWebAuthRepository CreateRepository() => new SqliteWebAuthRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbWebAuthRepositoryContractTests : WebAuthRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbWebAuthRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IWebAuthRepository CreateRepository() => new DynamoDbWebAuthRepository(_fixture.Provider);
}
