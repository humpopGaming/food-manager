using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using SQLite;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class BackfillSignInMethodsTests
{
    protected abstract ISignInMethodRepository Methods { get; }
    protected abstract IAsyncEnumerable<LegacyGoogleAccount> Source { get; }
    protected abstract Task<Guid> SeedLegacyAsync(string googleSubject, string email);
    protected abstract Task SeedNonGoogleAccountAsync();

    [Fact]
    public async Task Run_WritesAGoogleMethodForEachLegacyAccount_AndSkipsExisting()
    {
        var a = await SeedLegacyAsync($"bf-a-{Guid.NewGuid():N}", "a@example.com");
        var b = await SeedLegacyAsync($"bf-b-{Guid.NewGuid():N}", "b@example.com");
        await SeedNonGoogleAccountAsync();
        // b already has its method (e.g. the lazy read-through ran for it).
        var bSubject = (await Source.ToListAsync()).Single(x => x.AccountId == b).GoogleSubject;
        await Methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = SignInProviders.Google, Subject = bSubject, UserAccountId = b, AddedAt = DateTimeOffset.UtcNow });

        var report = await SignInMethodBackfill.RunAsync(Source, Methods, dryRun: false);

        // The DynamoDB table is shared by the tests of this class, so totals are lower bounds.
        Assert.True(report.Written >= 1);
        Assert.True(report.AlreadyPresent >= 1);
        Assert.True(report.Scanned >= 2);
        Assert.Single(await Methods.ListForAccountAsync(b));
        var aMethod = Assert.Single(await Methods.ListForAccountAsync(a));
        Assert.Equal(SignInProviders.Google, aMethod.Provider);
        Assert.Null(aMethod.Email); // the legacy address was never checked for email_verified
    }

    [Fact]
    public async Task Run_IsRerunnable_SecondRunWritesNothing()
    {
        await SeedLegacyAsync($"bf-c-{Guid.NewGuid():N}", "c@example.com");
        await SignInMethodBackfill.RunAsync(Source, Methods, dryRun: false);

        var second = await SignInMethodBackfill.RunAsync(Source, Methods, dryRun: false);

        Assert.Equal(0, second.Written);
        Assert.Equal(second.Scanned, second.AlreadyPresent);
    }

    [Fact]
    public async Task Run_DryRun_WritesNothingButReportsWhatItWould()
    {
        var id = await SeedLegacyAsync($"bf-d-{Guid.NewGuid():N}", "d@example.com");

        var report = await SignInMethodBackfill.RunAsync(Source, Methods, dryRun: true);

        Assert.True(report.Written >= 1);
        Assert.Empty(await Methods.ListForAccountAsync(id));
    }

    [Fact]
    public async Task Report_NeverContainsSubjectsOrAddresses()
    {
        var subject = $"bf-secret-{Guid.NewGuid():N}";
        await SeedLegacyAsync(subject, "secret.person@example.com");

        var report = await SignInMethodBackfill.RunAsync(Source, Methods, dryRun: false);

        var text = report.ToString();
        Assert.DoesNotContain(subject, text);
        Assert.DoesNotContain("secret.person", text);
        Assert.Contains("written", text, StringComparison.OrdinalIgnoreCase);
    }
}

internal static class AsyncEnumerableExtensions
{
    public static async Task<List<T>> ToListAsync<T>(this IAsyncEnumerable<T> source)
    {
        var list = new List<T>();
        await foreach (var item in source) list.Add(item);
        return list;
    }
}

public sealed class SqliteBackfillSignInMethodsTests : BackfillSignInMethodsTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-backfill-{Guid.NewGuid()}.db");
    private readonly SQLiteAsyncConnection _db;

    public SqliteBackfillSignInMethodsTests()
    {
        _db = new SQLiteAsyncConnection(_dbPath);
        _db.CreateTableAsync<UserAccount>().GetAwaiter().GetResult();
    }

    protected override ISignInMethodRepository Methods => new SqliteSignInMethodRepository(_dbPath);
    protected override IAsyncEnumerable<LegacyGoogleAccount> Source => LegacyGoogleAccounts.ReadSqliteAsync(_dbPath);

    protected override async Task<Guid> SeedLegacyAsync(string googleSubject, string email)
    {
        var id = Guid.NewGuid();
        await _db.InsertAsync(new UserAccount { Id = id, GoogleSubject = googleSubject, Email = email, Name = "N", CreatedAt = DateTimeOffset.UtcNow });
        return id;
    }

    protected override Task SeedNonGoogleAccountAsync() =>
        _db.InsertAsync(new UserAccount { Id = Guid.NewGuid(), GoogleSubject = null, Email = "x@example.com", Name = "N", CreatedAt = DateTimeOffset.UtcNow });

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbBackfillSignInMethodsTests : BackfillSignInMethodsTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbBackfillSignInMethodsTests(DynamoDbTestFixture fixture) => _fixture = fixture;

    protected override ISignInMethodRepository Methods => new DynamoDbSignInMethodRepository(_fixture.Provider);
    protected override IAsyncEnumerable<LegacyGoogleAccount> Source => LegacyGoogleAccounts.ReadDynamoDbAsync(_fixture.Provider);

    protected override async Task<Guid> SeedLegacyAsync(string googleSubject, string email)
    {
        var id = Guid.NewGuid();
        await Put(id, email, googleSubject);
        return id;
    }

    protected override Task SeedNonGoogleAccountAsync() => Put(Guid.NewGuid(), "x@example.com", null);

    private Task Put(Guid id, string email, string? googleSubject)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue($"USER#{id}"),
            ["SK"] = new AttributeValue("META"),
            ["Id"] = new AttributeValue(id.ToString()),
            ["Email"] = new AttributeValue(email),
            ["Name"] = new AttributeValue("N"),
            ["CreatedAt"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")),
        };
        if (googleSubject is not null)
        {
            item["GoogleSubject"] = new AttributeValue(googleSubject);
            item["GSI3PK"] = new AttributeValue($"GOOGLESUB#{googleSubject}");
        }
        return _fixture.Provider.Client.PutItemAsync(new PutItemRequest { TableName = _fixture.Provider.TableName, Item = item });
    }
}
