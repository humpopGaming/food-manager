using SQLite;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class UserAccountRepositoryContractTests
{
    protected abstract IUserAccountRepository CreateRepository();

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
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* sqlite-net-pcl connection pool may still hold the handle briefly — harmless temp-file leak, OS cleans up eventually */ } }
}

public sealed class DynamoDbUserAccountRepositoryContractTests : UserAccountRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbUserAccountRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IUserAccountRepository CreateRepository() => new DynamoDbUserAccountRepository(_fixture.Provider);
}
