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
    public async Task TryConsumeAsync_BoundAttempt_ConsumableWithin1h_ExpiredAfter_F012_2()
    {
        // Bound at ~55 min old → still consumable; a second attempt bound at ~65 min old → expired,
        // never consumed. (F012-2: a bound-but-unconsumed attempt was previously consumable forever.)
        var young = await CreateAsync(TimeSpan.FromMinutes(30));
        var old = await CreateAsync(TimeSpan.FromMinutes(30));
        await _sut.TryBindUserAccountAsync(young.Nonce, Guid.NewGuid());
        await _sut.TryBindUserAccountAsync(old.Nonce, Guid.NewGuid());
        await BackdateCreatedAtAsync(young.Nonce, TimeSpan.FromMinutes(55));
        await BackdateCreatedAtAsync(old.Nonce, TimeSpan.FromMinutes(65));

        var youngResult = await _sut.TryConsumeAsync(young.Nonce);
        var oldResult = await _sut.TryConsumeAsync(old.Nonce);

        Assert.Equal(ConnectAttemptConsumeOutcome.Consumed, youngResult.Outcome);
        Assert.Equal(ConnectAttemptConsumeOutcome.Expired, oldResult.Outcome);
        Assert.Null((await _sut.GetByNonceAsync(old.Nonce))!.ConsumedAt);
    }

    [Fact]
    public async Task TryConsumeAsync_WrongOriginatingDevice_NotConsumed_F012_1()
    {
        var attempt = await CreateAsync(TimeSpan.FromMinutes(30)); // OriginatingDeviceId = "device-1"
        await _sut.TryBindUserAccountAsync(attempt.Nonce, Guid.NewGuid());

        var wrong = await _sut.TryConsumeAsync(attempt.Nonce, "some-other-device");
        Assert.NotEqual(ConnectAttemptConsumeOutcome.Consumed, wrong.Outcome);
        Assert.Null((await _sut.GetByNonceAsync(attempt.Nonce))!.ConsumedAt);

        var right = await _sut.TryConsumeAsync(attempt.Nonce, "device-1");
        Assert.Equal(ConnectAttemptConsumeOutcome.Consumed, right.Outcome);
    }

    private async Task BackdateCreatedAtAsync(string nonce, TimeSpan age)
    {
        var db = new SQLite.SQLiteAsyncConnection(_dbPath);
        await db.ExecuteAsync("UPDATE ConnectAttempt SET CreatedAt = ? WHERE Nonce = ?",
            DateTimeOffset.UtcNow - age, nonce);
        await db.CloseAsync();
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
