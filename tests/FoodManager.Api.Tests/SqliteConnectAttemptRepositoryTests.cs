using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteConnectAttemptRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteConnectAttemptRepository _sut;

    public SqliteConnectAttemptRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteConnectAttemptRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    private Task<Shared.Models.ConnectAttempt> CreateAsync(TimeSpan? validFor = null) =>
        _sut.CreateAsync("nonce-" + Guid.NewGuid(), "challenge", Guid.NewGuid(), "Groceries", "device-1", "google-sub", validFor);

    [Fact]
    public async Task CreateAsync_PersistsContextAndFifteenMinuteExpiry()
    {
        var listId = Guid.NewGuid();
        var attempt = await _sut.CreateAsync("n1", "chal", listId, "Groceries", "device-1", "sub-1");

        Assert.Equal("n1", attempt.Nonce);
        Assert.Equal("chal", attempt.CodeChallenge);
        Assert.Equal(listId, attempt.OriginatingListId);
        Assert.Equal("device-1", attempt.OriginatingDeviceId);
        Assert.Equal("sub-1", attempt.InitiatingGoogleSubject);
        Assert.Null(attempt.UserAccountId);
        Assert.Null(attempt.ConsumedAt);
        var validityWindow = attempt.ExpiresAt - attempt.CreatedAt;
        Assert.True((validityWindow - TimeSpan.FromMinutes(15)).Duration() < TimeSpan.FromSeconds(2),
            $"expected ~15 min validity, got {validityWindow}");
    }

    [Fact]
    public async Task TryBindUserAccountAsync_LiveAttempt_Binds()
    {
        var attempt = await CreateAsync();
        var accountId = Guid.NewGuid();

        var bound = await _sut.TryBindUserAccountAsync(attempt.Nonce, accountId);

        Assert.True(bound);
        var reloaded = await _sut.GetByNonceAsync(attempt.Nonce);
        Assert.Equal(accountId, reloaded!.UserAccountId);
    }

    [Fact]
    public async Task TryBindUserAccountAsync_ExpiredAttempt_Refuses()
    {
        var attempt = await CreateAsync(TimeSpan.FromSeconds(-1));

        var bound = await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        Assert.False(bound);
        var reloaded = await _sut.GetByNonceAsync(attempt.Nonce);
        Assert.Null(reloaded!.UserAccountId);
    }

    [Fact]
    public async Task TryBindUserAccountAsync_AlreadyBound_Refuses()
    {
        var attempt = await CreateAsync();
        await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        var second = await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        Assert.False(second);
    }

    [Fact]
    public async Task TryConsumeAsync_UnboundAttempt_ReturnsNotBound()
    {
        var attempt = await CreateAsync();

        var result = await _sut.TryConsumeAsync(attempt.Nonce);

        Assert.Equal(ConnectAttemptConsumeOutcome.NotBound, result.Outcome);
    }

    [Fact]
    public async Task TryConsumeAsync_BoundAttempt_ConsumesOnce()
    {
        var attempt = await CreateAsync();
        await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        var first = await _sut.TryConsumeAsync(attempt.Nonce);
        var second = await _sut.TryConsumeAsync(attempt.Nonce);

        Assert.Equal(ConnectAttemptConsumeOutcome.Consumed, first.Outcome);
        Assert.Equal(ConnectAttemptConsumeOutcome.AlreadyConsumed, second.Outcome);
        Assert.NotNull(first.Attempt!.ConsumedAt);
    }

    [Fact]
    public async Task TryConsumeAsync_ExpiredUnconsumed_ReturnsExpired_AndNeverConsumes()
    {
        var attempt = await _sut.CreateAsync("n-exp", "chal", null, null, "device-1", null, TimeSpan.FromSeconds(-1));
        await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid()); // refused anyway

        var result = await _sut.TryConsumeAsync(attempt.Nonce);

        Assert.Equal(ConnectAttemptConsumeOutcome.Expired, result.Outcome);
        var reloaded = await _sut.GetByNonceAsync(attempt.Nonce);
        Assert.Null(reloaded!.ConsumedAt);
    }

    [Fact]
    public async Task TryConsumeAsync_BoundAttempt_StillConsumesAfterFifteenMinuteWindow()
    {
        // F2: bound within seconds, user reopens the app past the 15-min unbound window but well
        // within the 1-h resume window — the established server-side link must still be consumable.
        var attempt = await _sut.CreateAsync("n-late", "chal", null, null, "device-1", null, TimeSpan.FromMilliseconds(300));
        Assert.True(await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid()));
        await Task.Delay(500);

        var result = await _sut.TryConsumeAsync(attempt.Nonce);

        Assert.Equal(ConnectAttemptConsumeOutcome.Consumed, result.Outcome);
        Assert.NotNull(result.Attempt!.ConsumedAt);
    }

    [Fact]
    public async Task TryConsumeAsync_UnknownNonce_ReturnsNotFound()
    {
        var result = await _sut.TryConsumeAsync("no-such-nonce");

        Assert.Equal(ConnectAttemptConsumeOutcome.NotFound, result.Outcome);
    }

    [Fact]
    public async Task TryConsumeAsync_ConcurrentCallers_OnlyOneConsumes()
    {
        var attempt = await CreateAsync();
        await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        var results = await Task.WhenAll(
            _sut.TryConsumeAsync(attempt.Nonce),
            _sut.TryConsumeAsync(attempt.Nonce));

        Assert.Single(results, r => r.Outcome == ConnectAttemptConsumeOutcome.Consumed);
        Assert.Single(results, r => r.Outcome == ConnectAttemptConsumeOutcome.AlreadyConsumed);
    }
}
