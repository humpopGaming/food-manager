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
        await repo.IncrementAttemptsAsync(hash);
        await repo.MarkUsedAsync(hash);

        await repo.SaveAsync(State(hash, "new"));

        var read = await repo.GetAsync(hash);
        Assert.Equal("new", read!.CodeHmac);
        Assert.Equal(0, read.Attempts);
        Assert.False(read.Used);
    }

    [Fact]
    public async Task IncrementAttemptsAsync_CountsUpAtomically()
    {
        var repo = CreateRepository();
        var hash = NewHash();
        await repo.SaveAsync(State(hash));

        var counts = await Task.WhenAll(Enumerable.Range(0, 5).Select(_ => repo.IncrementAttemptsAsync(hash)));

        Assert.Equal(new[] { 1, 2, 3, 4, 5 }, counts.OrderBy(c => c).ToArray());
        Assert.Equal(5, (await repo.GetAsync(hash))!.Attempts);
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
    public async Task IncrementRateAsync_CountsPerKeyWithinTheWindow_AndResetsInTheNext()
    {
        var repo = CreateRepository();
        var key = $"EMAIL#{Guid.NewGuid():N}";
        var now = new DateTimeOffset(2026, 10, 10, 10, 30, 0, TimeSpan.Zero);
        var hour = TimeSpan.FromHours(1);

        Assert.Equal(1, await repo.IncrementRateAsync(key, now, hour));
        Assert.Equal(2, await repo.IncrementRateAsync(key, now.AddMinutes(5), hour));
        Assert.Equal(1, await repo.IncrementRateAsync($"{key}-other", now, hour));
        Assert.Equal(1, await repo.IncrementRateAsync(key, now.AddHours(1), hour));
    }

    [Fact]
    public async Task IncrementRateAsync_IsAtomicUnderConcurrency()
    {
        var repo = CreateRepository();
        var key = $"IP#{Guid.NewGuid():N}";
        var now = DateTimeOffset.UtcNow;

        var counts = await Task.WhenAll(Enumerable.Range(0, 8).Select(_ => repo.IncrementRateAsync(key, now, TimeSpan.FromHours(1))));

        Assert.Equal(Enumerable.Range(1, 8), counts.OrderBy(c => c));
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
