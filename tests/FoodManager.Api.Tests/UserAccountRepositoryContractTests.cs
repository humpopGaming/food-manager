using SQLite;
using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class UserAccountRepositoryContractTests
{
    protected abstract IUserAccountRepository CreateRepository();

    /// <summary>The method store over the same backing store as <see cref="CreateRepository"/>.</summary>
    protected abstract ISignInMethodRepository CreateMethods();

    /// <summary>Writes a pre-feature account row: a <c>GoogleSubject</c> and no sign-in method.</summary>
    protected abstract Task<Guid> SeedLegacyGoogleAccountAsync(string googleSubject, string email, string name);

    [Fact]
    public async Task GetOrCreateByGoogleSubjectAsync_FirstCall_CreatesAccount()
    {
        var repo = CreateRepository();

        var account = await repo.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice");

        Assert.Equal("sub-1", account.GoogleSubject);
        Assert.Equal("alice@example.com", account.Email);
    }

    [Fact]
    public async Task GetOrCreateByGoogleSubjectAsync_SecondCall_ReturnsSameAccountAndUpdatesProfile()
    {
        var repo = CreateRepository();
        var first = await repo.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@old.com", "Alice Old");

        var second = await repo.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@new.com", "Alice New");

        Assert.Equal(first.Id, second.Id);
        Assert.Equal("alice@new.com", second.Email);
        Assert.Equal("Alice New", second.Name);
    }

    [Fact]
    public async Task GetOrCreateBySignInAsync_FirstCall_CreatesAccountAndMethod()
    {
        var repo = CreateRepository();
        var methods = CreateMethods();

        var account = await repo.GetOrCreateBySignInAsync(SignInProviders.Amazon, "amzn-1", "a@example.com", "Amy");

        Assert.Equal("a@example.com", account.Email);
        Assert.Equal("Amy", account.Name);
        var method = await methods.FindAsync(SignInProviders.Amazon, "amzn-1");
        Assert.Equal(account.Id, method!.UserAccountId);
        Assert.Equal("a@example.com", method.Email);
        Assert.Equal(account.Id, (await repo.GetOrCreateBySignInAsync(SignInProviders.Amazon, "amzn-1", "a@example.com", "Amy")).Id);
    }

    [Fact]
    public async Task GetOrCreateBySignInAsync_TenConcurrentFirstCalls_YieldOneAccount()
    {
        var repo = CreateRepository();
        var methods = CreateMethods();

        var accounts = await Task.WhenAll(Enumerable.Range(0, 10)
            .Select(_ => Task.Run(() => repo.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-race", null, null))));

        Assert.Single(accounts.Select(a => a.Id).Distinct());
        var winner = accounts[0];
        Assert.Single(await methods.ListForAccountAsync(winner.Id));
        Assert.NotNull(await repo.GetByIdAsync(winner.Id));
    }

    [Fact]
    public async Task GetOrCreateBySignInAsync_PreFeatureGoogleAccount_IsFoundAndGetsItsMethodWritten()
    {
        var repo = CreateRepository();
        var methods = CreateMethods();
        var legacyId = await SeedLegacyGoogleAccountAsync("legacy-sub", "old@example.com", "Old");
        Assert.Null(await methods.FindAsync(SignInProviders.Google, "legacy-sub"));

        var account = await repo.GetOrCreateBySignInAsync(SignInProviders.Google, "legacy-sub", "new@example.com", "New");

        Assert.Equal(legacyId, account.Id);
        Assert.Equal("new@example.com", account.Email);
        var method = await methods.FindAsync(SignInProviders.Google, "legacy-sub");
        Assert.Equal(legacyId, method!.UserAccountId);
        // The legacy row's address was stored before email_verified was checked: never copied onto the
        // method row, where it would count as proved.
        Assert.Null(method.Email);
    }

    [Fact]
    public async Task GetOrCreateBySignInAsync_GoogleAccountKeepsGoogleSubject_OtherProvidersStoreNull()
    {
        var repo = CreateRepository();

        var google = await repo.GetOrCreateBySignInAsync(SignInProviders.Google, "g-sub", "g@example.com", "G");
        var email = await repo.GetOrCreateBySignInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("e@example.com"), "e@example.com", null);
        var email2 = await repo.GetOrCreateBySignInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("e2@example.com"), "e2@example.com", null);

        Assert.Equal("g-sub", (await repo.GetByIdAsync(google.Id))!.GoogleSubject);
        Assert.Null((await repo.GetByIdAsync(email.Id))!.GoogleSubject);
        Assert.NotEqual(email.Id, email2.Id); // many accounts without a Google subject are allowed
    }

    [Fact]
    public async Task GetOrCreateBySignInAsync_NeverMatchesAccountsByEmailAddress()
    {
        var repo = CreateRepository();

        var amazon = await repo.GetOrCreateBySignInAsync(SignInProviders.Amazon, "same-email-a", "same@example.com", "A");
        var google = await repo.GetOrCreateBySignInAsync(SignInProviders.Google, "same-email-g", "same@example.com", "G");

        Assert.NotEqual(amazon.Id, google.Id);
    }

    [Fact]
    public async Task SetEmailAsync_ChangesTheDisplayAddress_AndIgnoresAnUnknownAccount()
    {
        var repo = CreateRepository();
        var account = await repo.GetOrCreateBySignInAsync(SignInProviders.Amazon, "set-email", "old@example.com", "Amy");

        await repo.SetEmailAsync(account.Id, "new@example.com");
        await repo.SetEmailAsync(account.Id, string.Empty);
        await repo.SetEmailAsync(Guid.NewGuid(), "ghost@example.com"); // must not throw or create

        Assert.Equal(string.Empty, (await repo.GetByIdAsync(account.Id))!.Email);
        await repo.SetEmailAsync(account.Id, "new@example.com");
        Assert.Equal("new@example.com", (await repo.GetByIdAsync(account.Id))!.Email);
    }

    [Fact]
    public async Task ClearGoogleSubjectAsync_ForgetsTheLegacySubject_SoTheAccountIsNoLongerFoundByIt()
    {
        var repo = CreateRepository();
        var methods = CreateMethods();
        var account = await repo.GetOrCreateBySignInAsync(SignInProviders.Google, "clear-sub", "g@example.com", "G");
        var method = await methods.FindAsync(SignInProviders.Google, "clear-sub");
        await methods.DeleteAsync(account.Id, method!.Id);

        await repo.ClearGoogleSubjectAsync(account.Id);
        await repo.ClearGoogleSubjectAsync(account.Id); // idempotent
        await repo.ClearGoogleSubjectAsync(Guid.NewGuid()); // unknown: no-op

        Assert.Null((await repo.GetByIdAsync(account.Id))!.GoogleSubject);
        var signedInAgain = await repo.GetOrCreateBySignInAsync(SignInProviders.Google, "clear-sub", "g@example.com", "G");
        Assert.NotEqual(account.Id, signedInAgain.Id);
    }

    [Fact]
    public async Task GetByIdAsync_UnknownId_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.GetByIdAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task SetDesignatedHouseholdAsync_ThenGetByIdAsync_ReflectsDesignation()
    {
        var repo = CreateRepository();
        var account = await repo.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice");
        var householdId = Guid.NewGuid();

        await repo.SetDesignatedHouseholdAsync(account.Id, householdId);

        var fetched = await repo.GetByIdAsync(account.Id);
        Assert.Equal(householdId, fetched!.DesignatedHouseholdId);
    }

    [Fact]
    public async Task ClearDesignatedHouseholdAsync_RemovesDesignation()
    {
        var repo = CreateRepository();
        var account = await repo.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice");
        await repo.SetDesignatedHouseholdAsync(account.Id, Guid.NewGuid());

        await repo.ClearDesignatedHouseholdAsync(account.Id);

        var fetched = await repo.GetByIdAsync(account.Id);
        Assert.Null(fetched!.DesignatedHouseholdId);
    }

    [Fact]
    public async Task DeleteAsync_RemovesTheAccountAndItsGoogleIdentityLookup()
    {
        var repo = CreateRepository();
        var account = await repo.GetOrCreateByGoogleSubjectAsync("sub-del", "alice@example.com", "Alice");
        var other = await repo.GetOrCreateByGoogleSubjectAsync("sub-keep", "bob@example.com", "Bob");

        await repo.DeleteAsync(account.Id);

        Assert.Null(await repo.GetByIdAsync(account.Id));
        Assert.NotNull(await repo.GetByIdAsync(other.Id));
        // The Google identity no longer resolves to the old account: signing in again starts fresh.
        var recreated = await repo.GetOrCreateByGoogleSubjectAsync("sub-del", "alice@example.com", "Alice");
        Assert.NotEqual(account.Id, recreated.Id);
    }

    [Fact]
    public async Task DeleteAsync_UnknownAccount_IsANoOp()
    {
        var repo = CreateRepository();

        await repo.DeleteAsync(Guid.NewGuid()); // must not throw
    }
}

public sealed class SqliteUserAccountRepositoryContractTests : UserAccountRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override IUserAccountRepository CreateRepository() => new SqliteUserAccountRepository(_dbPath);
    protected override ISignInMethodRepository CreateMethods() => new SqliteSignInMethodRepository(_dbPath);

    protected override async Task<Guid> SeedLegacyGoogleAccountAsync(string googleSubject, string email, string name)
    {
        CreateRepository(); // ensure schema exists lazily below
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var id = Guid.NewGuid();
        await db.InsertAsync(new UserAccount { Id = id, GoogleSubject = googleSubject, Email = email, Name = name, CreatedAt = DateTimeOffset.UtcNow });
        return id;
    }
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbUserAccountRepositoryContractTests : UserAccountRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbUserAccountRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IUserAccountRepository CreateRepository() => new DynamoDbUserAccountRepository(_fixture.Provider, new DynamoDbSignInMethodRepository(_fixture.Provider));
    protected override ISignInMethodRepository CreateMethods() => new DynamoDbSignInMethodRepository(_fixture.Provider);

    protected override async Task<Guid> SeedLegacyGoogleAccountAsync(string googleSubject, string email, string name)
    {
        var id = Guid.NewGuid();
        await _fixture.Provider.Client.PutItemAsync(new PutItemRequest
        {
            TableName = _fixture.Provider.TableName,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue($"USER#{id}"),
                ["SK"] = new AttributeValue("META"),
                ["GSI3PK"] = new AttributeValue($"GOOGLESUB#{googleSubject}"),
                ["Id"] = new AttributeValue(id.ToString()),
                ["GoogleSubject"] = new AttributeValue(googleSubject),
                ["Email"] = new AttributeValue(email),
                ["Name"] = new AttributeValue(name),
                ["CreatedAt"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")),
            },
        });
        return id;
    }

    [Fact]
    public async Task NonGoogleAccount_HasNoGsi3Entry()
    {
        var account = await CreateRepository().GetOrCreateBySignInAsync(SignInProviders.Amazon, "no-gsi3", null, null);

        var item = await _fixture.Provider.Client.GetItemAsync(_fixture.Provider.TableName, new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue($"USER#{account.Id}"),
            ["SK"] = new AttributeValue("META"),
        });
        Assert.False(item.Item.ContainsKey("GSI3PK"));
        Assert.False(item.Item.ContainsKey("GoogleSubject"));
    }
}
