using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class EmailCodeRepositoryContractTests
{
    protected abstract IEmailCodeRepository CreateRepository();

    private static string NewHash() => $"hash-{Guid.NewGuid():N}";

    private static EmailCodeState State(string hash, string code = "hmac-1", string requestId = "req-1", DateTimeOffset? sentAt = null) => new()
    {
        EmailHash = hash,
        CodeHmac = code,
        RequestId = requestId,
        SentAt = sentAt ?? DateTimeOffset.UtcNow,
        ExpiresAt = (sentAt ?? DateTimeOffset.UtcNow).AddMinutes(10),
    };

    [Fact]
    public async Task GetAsync_Unknown_ReturnsNull()
    {
        Assert.Null(await CreateRepository().GetAsync(NewHash()));
    }

    [Fact]
    public async Task SaveAsync_ThenGet_RoundTripsEveryField()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        var state = State(hash, "hmac-xyz", "req-9");

        await repo.SaveAsync(state);

        var read = await repo.GetAsync(hash);
        Assert.NotNull(read);
        Assert.Equal("hmac-xyz", read!.CodeHmac);
        Assert.Equal("req-9", read.RequestId);
        Assert.Equal(0, read.Attempts);
        Assert.False(read.Used);
        Assert.Equal(state.ExpiresAt.ToUnixTimeSeconds(), read.ExpiresAt.ToUnixTimeSeconds());
        Assert.Equal(state.SentAt.ToUnixTimeSeconds(), read.SentAt.ToUnixTimeSeconds());
    }

    [Fact]
    public async Task SaveAsync_ReplacesPriorStateIncludingAttemptsAndUsed()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash, "old"));
        await repo.TryTakeAttemptAsync(hash, 5);
        await repo.MarkUsedAsync(hash);

        await repo.SaveAsync(State(hash, "new"));

        var read = await repo.GetAsync(hash);
        Assert.Equal("new", read!.CodeHmac);
        Assert.Equal(0, read.Attempts);
        Assert.False(read.Used);
    }

    [Fact]
    public async Task SaveAsync_ThenGet_RoundTripsTheIssueTime_AndAResendKeepsIt()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        var state = State(hash);
        var issued = new DateTimeOffset(2026, 10, 10, 9, 0, 0, TimeSpan.Zero);
        state.IssuedAt = issued;
        await repo.SaveAsync(state);

        Assert.Equal(issued, (await repo.GetAsync(hash))!.IssuedAt);
        Assert.True(await repo.MarkResentAsync(hash, "r2", issued.AddMinutes(2), issued.AddMinutes(12)));
        Assert.Equal(issued, (await repo.GetAsync(hash))!.IssuedAt);
    }

    [Fact]
    public async Task SaveAsync_ThenGet_RoundTripsTheSalt()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        var state = State(hash);
        state.Salt = "salt-123";

        await repo.SaveAsync(state);

        Assert.Equal("salt-123", (await repo.GetAsync(hash))!.Salt);
    }

    [Fact]
    public async Task TryTakeAttemptAsync_UnderParallelLoad_GrantsExactlyTheMaximum_EachWithItsOwnCount()
    {
        // A read-after-update on SQLite once let a sixth caller through under load (flaky in the
        // service's parallel-guess test); the slot and its count now come from one statement.
        var repo = CreateRepository();
        for (var round = 0; round < 25; round++)
        {
            var hash = NewHash();
            await repo.SaveAsync(State(hash));

            var results = await Task.WhenAll(Enumerable.Range(0, 30).Select(_ => repo.TryTakeAttemptAsync(hash, 5)));

            Assert.Equal(new[] { 1, 2, 3, 4, 5 }, results.Where(r => r is not null).Select(r => r!.Value).Order().ToArray());
        }
    }

    [Fact]
    public async Task TryIncrementRateAsync_UnderParallelLoad_NeverExceedsTheLimit()
    {
        var repo = CreateRepository();
        var now = new DateTimeOffset(2026, 10, 10, 10, 0, 0, TimeSpan.Zero);
        for (var round = 0; round < 25; round++)
        {
            var key = $"K#{Guid.NewGuid():N}";

            var results = await Task.WhenAll(Enumerable.Range(0, 30).Select(_ => repo.TryIncrementRateAsync(key, now, TimeSpan.FromHours(1), 7)));

            Assert.Equal(new[] { 1, 2, 3, 4, 5, 6, 7 }, results.Where(r => r is not null).Select(r => r!.Value).Order().ToArray());
        }
    }

    [Fact]
    public async Task TryTakeAttemptAsync_CountsUp_AndNeverGoesPastTheMaximum()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash));

        var taken = new List<int?>();
        for (var i = 0; i < 7; i++) taken.Add(await repo.TryTakeAttemptAsync(hash, 5));

        Assert.Equal(new int?[] { 1, 2, 3, 4, 5, null, null }, taken);
        Assert.Equal(5, (await repo.GetAsync(hash))!.Attempts);
    }

    [Fact]
    public async Task TryTakeAttemptAsync_IsAtomicUnderConcurrency_ExactlyMaxSlotsAreGranted()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash));

        var results = await Task.WhenAll(Enumerable.Range(0, 20).Select(_ => repo.TryTakeAttemptAsync(hash, 5)));

        Assert.Equal(5, results.Count(r => r is not null));
        Assert.Equal(new[] { 1, 2, 3, 4, 5 }, results.Where(r => r is not null).Select(r => r!.Value).OrderBy(c => c).ToArray());
        Assert.Equal(5, (await repo.GetAsync(hash))!.Attempts);
    }

    [Fact]
    public async Task TryTakeAttemptAsync_NoCodeOrAUsedCode_GetsNoSlot()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        Assert.Null(await repo.TryTakeAttemptAsync(hash, 5));

        await repo.SaveAsync(State(hash));
        await repo.MarkUsedAsync(hash);

        Assert.Null(await repo.TryTakeAttemptAsync(hash, 5));
    }

    [Fact]
    public async Task MarkResentAsync_UpdatesTheRequestIdSendTimeAndExpiry_NeverTheAttempts()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        var sentAt = new DateTimeOffset(2026, 10, 10, 10, 0, 0, TimeSpan.Zero);
        var state = State(hash, "hmac-1", "req-1", sentAt);
        state.Salt = "salt-1";
        await repo.SaveAsync(state);
        await repo.TryTakeAttemptAsync(hash, 5);
        await repo.TryTakeAttemptAsync(hash, 5);

        Assert.True(await repo.MarkResentAsync(hash, "req-2", sentAt.AddSeconds(90), sentAt.AddSeconds(90).AddMinutes(10)));

        var read = (await repo.GetAsync(hash))!;
        Assert.Equal("req-2", read.RequestId);
        Assert.Equal(sentAt.AddSeconds(90).ToUnixTimeSeconds(), read.SentAt.ToUnixTimeSeconds());
        Assert.Equal(2, read.Attempts);
        Assert.Equal("hmac-1", read.CodeHmac);
        Assert.Equal("salt-1", read.Salt);
        Assert.Equal(sentAt.AddSeconds(90).AddMinutes(10).ToUnixTimeSeconds(), read.ExpiresAt.ToUnixTimeSeconds());
    }

    [Fact]
    public async Task MarkResentAsync_NoCodeOrAUsedCode_ReturnsFalse()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        Assert.False(await repo.MarkResentAsync(hash, "r", DateTimeOffset.UtcNow, DateTimeOffset.UtcNow.AddMinutes(10)));

        await repo.SaveAsync(State(hash));
        await repo.MarkUsedAsync(hash);

        Assert.False(await repo.MarkResentAsync(hash, "r", DateTimeOffset.UtcNow, DateTimeOffset.UtcNow.AddMinutes(10)));
    }

    [Fact]
    public async Task MarkUsedAsync_SucceedsExactlyOnce()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash));

        var results = await Task.WhenAll(Enumerable.Range(0, 4).Select(_ => repo.MarkUsedAsync(hash)));

        Assert.Equal(1, results.Count(r => r));
        Assert.True((await repo.GetAsync(hash))!.Used);
    }

    [Fact]
    public async Task MarkUsedAsync_UnknownCode_ReturnsFalse()
    {
        Assert.False(await CreateRepository().MarkUsedAsync(NewHash()));
    }

    [Fact]
    public async Task DeleteAsync_RemovesTheCode_AndIsIdempotent()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash));

        await repo.DeleteAsync(hash);
        await repo.DeleteAsync(hash);

        Assert.Null(await repo.GetAsync(hash));
    }

    [Fact]
    public async Task TryIncrementRateAsync_CountsPerKeyWithinTheWindow_AndResetsInTheNext()
    {
        var repo = CreateRepository();
        var key = $"EMAIL#{Guid.NewGuid():N}";
        var now = new DateTimeOffset(2026, 10, 10, 10, 30, 0, TimeSpan.Zero);
        var hour = TimeSpan.FromHours(1);

        Assert.Equal(1, await repo.TryIncrementRateAsync(key, now, hour, 5));
        Assert.Equal(2, await repo.TryIncrementRateAsync(key, now.AddMinutes(5), hour, 5));
        Assert.Equal(1, await repo.TryIncrementRateAsync($"{key}-other", now, hour, 5));
        Assert.Equal(1, await repo.TryIncrementRateAsync(key, now.AddHours(1), hour, 5));
    }

    [Fact]
    public async Task TryIncrementRateAsync_AtTheLimit_RefusesWithoutIncrementing()
    {
        var repo = CreateRepository();
        var key = $"EMAIL#{Guid.NewGuid():N}";
        var now = new DateTimeOffset(2026, 10, 10, 10, 30, 0, TimeSpan.Zero);
        var hour = TimeSpan.FromHours(1);
        Assert.Equal(1, await repo.TryIncrementRateAsync(key, now, hour, 2));
        Assert.Equal(2, await repo.TryIncrementRateAsync(key, now, hour, 2));

        for (var i = 0; i < 5; i++) Assert.Null(await repo.TryIncrementRateAsync(key, now, hour, 2));

        // Refused calls took nothing: after one release the next call is allowed again.
        await repo.ReleaseRateAsync(key, now, hour);
        Assert.Equal(2, await repo.TryIncrementRateAsync(key, now, hour, 2));
    }

    [Fact]
    public async Task TryIncrementRateAsync_IsAtomicUnderConcurrency_ExactlyLimitCallsSucceed()
    {
        var repo = CreateRepository();
        var key = $"IP#{Guid.NewGuid():N}";
        var now = DateTimeOffset.UtcNow;

        var results = await Task.WhenAll(Enumerable.Range(0, 12).Select(_ => repo.TryIncrementRateAsync(key, now, TimeSpan.FromHours(1), 8)));

        Assert.Equal(Enumerable.Range(1, 8), results.Where(r => r is not null).Select(r => r!.Value).OrderBy(c => c));
        Assert.Equal(4, results.Count(r => r is null));
    }

    [Fact]
    public async Task ReleaseRateAsync_NeverGoesBelowZero_AndIsHarmlessWithNoCounter()
    {
        var repo = CreateRepository();
        var key = $"EMAIL#{Guid.NewGuid():N}";
        var now = DateTimeOffset.UtcNow;
        var hour = TimeSpan.FromHours(1);

        await repo.ReleaseRateAsync(key, now, hour); // no counter yet
        Assert.Equal(1, await repo.TryIncrementRateAsync(key, now, hour, 5));
        await repo.ReleaseRateAsync(key, now, hour);
        await repo.ReleaseRateAsync(key, now, hour);

        Assert.Equal(1, await repo.TryIncrementRateAsync(key, now, hour, 5));
    }
}

public sealed class SqliteEmailCodeRepositoryContractTests : EmailCodeRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-emailcode-{Guid.NewGuid()}.db");
    protected override IEmailCodeRepository CreateRepository() => new SqliteEmailCodeRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbEmailCodeRepositoryContractTests : EmailCodeRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbEmailCodeRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IEmailCodeRepository CreateRepository() => new DynamoDbEmailCodeRepository(_fixture.Provider);
}
