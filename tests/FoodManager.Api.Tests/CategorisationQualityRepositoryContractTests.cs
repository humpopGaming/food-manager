using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Spec 033: both categorisation quality stores behave the same.</summary>
public abstract class CategorisationQualityRepositoryContractTests
{
    protected abstract ICategorisationQualityRepository CreateRepository();

    // A day of its own per test: the DynamoDB table is shared by the whole class.
    private static DateTimeOffset AFutureInstant() =>
        DateTimeOffset.UtcNow.AddDays(Random.Shared.Next(1, 3000));

    private static OutcomeData Outcome() => new()
    {
        Schema = 1, Outcome = "accepted", Source = "seed", Similarity = 0.65, Margin = 0.2, ExactSeedMatch = false,
        ModelSha = "0a1b2c3d4e5f", SeedSha = "abcdef012345", AddPath = "typed", SuggestedKey = "dairy",
        CategoriesBucket = "6-10", CorrectionsBucket = "0", SecondsSinceAdd = 120, AppVersion = "0.1.057+1",
    };

    private static SharedNameData Name(string name) => new()
    {
        Schema = 1, Name = name, Outcome = "unfiled", FromKey = "uncategorised", Similarity = 0.4, Source = "seed",
        ExactSeedMatch = false, ModelSha = "0a1b2c3d4e5f", SeedSha = "abcdef012345", AddPath = "typed",
        AppVersion = "0.1.057+1",
    };

    [Fact]
    public async Task OutcomesAreListedByDay_WithTheirExpiry()
    {
        var repo = CreateRepository();
        var at = AFutureInstant();
        var stored = new StoredOutcome(Guid.NewGuid().ToString(), at, at.AddDays(90).ToUnixTimeSeconds(), Outcome());

        await repo.AddOutcomeAsync(stored);

        Assert.Equal(stored, Assert.Single(await repo.ListOutcomesAsync(stored.Day)));
        Assert.Empty(await repo.ListOutcomesAsync(stored.Day.AddDays(1)));
    }

    [Fact]
    public async Task SharedNamesKeepTheExactTextAndSenderHash()
    {
        var repo = CreateRepository();
        var stored = StoredSharedName.On(AFutureInstant(), 90, "0123456789abcdef", Name("=Crème \"brûlée\" <b> 🥛"));

        await repo.AddSharedNameAsync(stored);

        Assert.Equal(stored, Assert.Single(await repo.ListSharedNamesAsync(stored.Day)));
    }

    [Fact]
    public void ASharedNameKeepsTheDayOnly()
    {
        var name = StoredSharedName.On(new DateTimeOffset(2026, 3, 1, 23, 59, 58, 123, TimeSpan.Zero), 90, "h", Name("a"));

        Assert.Equal(new DateTimeOffset(2026, 3, 1, 0, 0, 0, TimeSpan.Zero), name.ReceivedAt);
        Assert.Equal(new DateTimeOffset(2026, 5, 30, 0, 0, 0, TimeSpan.Zero).ToUnixTimeSeconds(), name.ExpiresAtEpoch);
        Assert.NotEqual(name.Id, StoredSharedName.On(name.ReceivedAt, 90, "h", Name("a")).Id);
    }

    [Fact]
    public async Task TheDailySaltIsStableWithinADay_EvenWhenCreatedConcurrently()
    {
        var repo = CreateRepository();
        var day = DateOnly.FromDateTime(AFutureInstant().UtcDateTime);

        var salts = await Task.WhenAll(Enumerable.Range(0, 8).Select(_ => repo.GetOrCreateSaltAsync(day)));

        Assert.Equal(32, salts[0].Length);
        Assert.All(salts, s => Assert.Equal(salts[0], s));
        Assert.NotEqual(salts[0], await repo.GetOrCreateSaltAsync(day.AddDays(1)));
    }

    [Fact]
    public async Task TheSenderCounterStopsExactlyAtTheCap_EvenConcurrently()
    {
        var repo = CreateRepository();
        var day = DateOnly.FromDateTime(AFutureInstant().UtcDateTime);

        var results = await Task.WhenAll(Enumerable.Range(0, 12).Select(_ => repo.TryIncrementSenderAsync(day, "aaaa", 5)));

        Assert.Equal(5, results.Count(r => r));
        Assert.True(await repo.TryIncrementSenderAsync(day, "bbbb", 5));
        Assert.True(await repo.TryIncrementSenderAsync(day.AddDays(1), "aaaa", 5));
    }

    [Fact]
    public async Task ResetForgetsEverything()
    {
        var repo = CreateRepository();
        var at = AFutureInstant();
        var stored = new StoredOutcome(Guid.NewGuid().ToString(), at, at.AddDays(90).ToUnixTimeSeconds(), Outcome());
        await repo.AddOutcomeAsync(stored);
        await repo.TryIncrementSenderAsync(stored.Day, "aaaa", 1);

        await repo.ResetAsync();

        Assert.Empty(await repo.ListOutcomesAsync(stored.Day));
        Assert.True(await repo.TryIncrementSenderAsync(stored.Day, "aaaa", 1));
    }
}

public sealed class JsonCategorisationQualityRepositoryTests : CategorisationQualityRepositoryContractTests, IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), $"foodmgr-catq-{Guid.NewGuid():N}");

    protected override ICategorisationQualityRepository CreateRepository() => new JsonCategorisationQualityRepository(_dir);

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    [Fact]
    public async Task ExpiredRowsArePrunedOnTheNextWrite()
    {
        var repo = new JsonCategorisationQualityRepository(_dir);
        var old = DateTimeOffset.UtcNow.AddDays(-91);
        var name = new SharedNameData
        {
            Schema = 1, Name = "Milk", Outcome = "unfiled", FromKey = "uncategorised", Similarity = 0, Source = "none",
            ExactSeedMatch = false, ModelSha = "0a1b2c3d4e5f", SeedSha = "abcdef012345", AddPath = "typed",
            AppVersion = "1",
        };
        var expired = new StoredSharedName("old", old, old.AddDays(90).ToUnixTimeSeconds(), "h", name);
        await repo.AddSharedNameAsync(expired);
        await repo.TryIncrementSenderAsync(DateOnly.FromDateTime(DateTime.UtcNow), "h", 5);

        Assert.Empty(await repo.ListSharedNamesAsync(expired.Day));
        Assert.DoesNotContain("Milk", await File.ReadAllTextAsync(Path.Combine(_dir, "categorisation-quality.json")));
    }
}

public sealed class DynamoDbCategorisationQualityRepositoryTests(DynamoDbErrorsTestFixture fixture)
    : CategorisationQualityRepositoryContractTests, IClassFixture<DynamoDbErrorsTestFixture>
{
    // Same PK/SK-only schema as the errors table, so its fixture does.
    protected override ICategorisationQualityRepository CreateRepository() =>
        new DynamoDbCategorisationQualityRepository(fixture.Provider);

    [Fact]
    public async Task ASharedNamesKeyAndAttributesHoldNoTimeOfDay()
    {
        var name = StoredSharedName.On(DateTimeOffset.UtcNow.AddDays(4000), 90, "h", new SharedNameData
        {
            Schema = 1, Name = "Milk", Outcome = "unfiled", FromKey = "uncategorised", Similarity = 0, Source = "none",
            ExactSeedMatch = false, ModelSha = "unknown", SeedSha = "unknown", AddPath = "typed", AppVersion = "1",
        });

        await CreateRepository().AddSharedNameAsync(name);

        var page = await fixture.Provider.Client.QueryAsync(new QueryRequest
        {
            TableName = fixture.Provider.TableName,
            KeyConditionExpression = "PK = :pk",
            ExpressionAttributeValues = new() { [":pk"] = new($"NAME#{name.Day:yyyy-MM-dd}") },
        });
        var item = Assert.Single(page.Items);
        Assert.Equal($"{name.Day:yyyy-MM-dd}#{name.Id}", item["SK"].S);
        Assert.Equal($"{name.Day:yyyy-MM-dd}", item["ReceivedAt"].S);
    }
}
