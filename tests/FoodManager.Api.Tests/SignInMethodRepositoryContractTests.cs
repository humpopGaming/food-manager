using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class SignInMethodRepositoryContractTests
{
    protected abstract ISignInMethodRepository CreateRepository();

    protected static SignInMethod Method(Guid accountId, string provider = SignInProviders.Amazon, string? subject = null, string? email = null) => new()
    {
        Id = Guid.NewGuid(),
        Provider = provider,
        Subject = subject ?? $"sub-{Guid.NewGuid():N}",
        UserAccountId = accountId,
        Email = email,
        AddedAt = DateTimeOffset.UtcNow,
    };

    [Fact]
    public async Task TryAddAsync_NewMethod_IsAddedAndFindable()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var method = Method(accountId, SignInProviders.Microsoft, "ms-1", "a@example.com");

        var result = await repo.TryAddAsync(method);

        Assert.Equal(AddSignInMethodOutcome.Added, result.Outcome);
        var found = await repo.FindAsync(SignInProviders.Microsoft, "ms-1");
        Assert.NotNull(found);
        Assert.Equal(accountId, found!.UserAccountId);
        Assert.Equal(method.Id, found.Id);
        Assert.Equal("a@example.com", found.Email);
    }

    [Fact]
    public async Task FindAsync_Unknown_ReturnsNull()
    {
        var repo = CreateRepository();

        Assert.Null(await repo.FindAsync(SignInProviders.Amazon, $"nope-{Guid.NewGuid():N}"));
    }

    [Fact]
    public async Task TryAddAsync_SameMethodSameAccount_ReportsAlreadyOnThisAccount()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var first = Method(accountId, subject: "dup-1");
        await repo.TryAddAsync(first);

        var result = await repo.TryAddAsync(Method(accountId, subject: "dup-1"));

        Assert.Equal(AddSignInMethodOutcome.AlreadyOnThisAccount, result.Outcome);
        Assert.Single(await repo.ListForAccountAsync(accountId));
    }

    [Fact]
    public async Task TryAddAsync_MethodOfAnotherAccount_ReportsBelongsToOtherAndDoesNotMove()
    {
        var repo = CreateRepository();
        var owner = Guid.NewGuid();
        var intruder = Guid.NewGuid();
        await repo.TryAddAsync(Method(owner, subject: "shared-1"));

        var result = await repo.TryAddAsync(Method(intruder, subject: "shared-1"));

        Assert.Equal(AddSignInMethodOutcome.BelongsToOther, result.Outcome);
        Assert.Equal(owner, result.OtherAccountId);
        Assert.Equal(owner, (await repo.FindAsync(SignInProviders.Amazon, "shared-1"))!.UserAccountId);
        Assert.Empty(await repo.ListForAccountAsync(intruder));
    }

    [Fact]
    public async Task ListForAccountAsync_ReturnsOnlyThatAccountsMethodsOldestFirst()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var older = Method(accountId, subject: "l-1");
        older.AddedAt = DateTimeOffset.UtcNow.AddMinutes(-5);
        var newer = Method(accountId, SignInProviders.Google, "l-2");
        await repo.TryAddAsync(newer);
        await repo.TryAddAsync(older);
        await repo.TryAddAsync(Method(Guid.NewGuid()));

        var list = await repo.ListForAccountAsync(accountId);

        Assert.Equal(new[] { older.Id, newer.Id }, list.Select(m => m.Id).ToArray());
    }

    [Fact]
    public async Task DeleteAsync_RemovesTheMethodAndItsLookup()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var method = Method(accountId, subject: "del-1", email: "x@example.com");
        await repo.TryAddAsync(method);

        var deleted = await repo.DeleteAsync(accountId, method.Id);

        Assert.True(deleted);
        Assert.Null(await repo.FindAsync(SignInProviders.Amazon, "del-1"));
        Assert.Empty(await repo.ListForAccountAsync(accountId));
    }

    [Fact]
    public async Task TryRemoveKeepingOneAsync_RemovesAMethodWhileAnotherRemains()
    {
        var repo = CreateRepository();
        var account = Guid.NewGuid();
        var keep = Method(account, SignInProviders.Email, $"k-{Guid.NewGuid():N}");
        var drop = Method(account, SignInProviders.Amazon, $"d-{Guid.NewGuid():N}");
        await repo.TryAddAsync(keep);
        await repo.TryAddAsync(drop);

        var outcome = await repo.TryRemoveKeepingOneAsync(account, drop.Id);

        Assert.Equal(RemoveSignInMethodOutcome.Removed, outcome);
        Assert.Null(await repo.FindAsync(drop.Provider, drop.Subject));
        Assert.Equal(keep.Id, Assert.Single(await repo.ListForAccountAsync(account)).Id);
    }

    [Fact]
    public async Task TryRemoveKeepingOneAsync_TheLastMethod_IsRefusedAndNothingChanges()
    {
        var repo = CreateRepository();
        var account = Guid.NewGuid();
        var only = Method(account);
        await repo.TryAddAsync(only);

        Assert.Equal(RemoveSignInMethodOutcome.LastMethod, await repo.TryRemoveKeepingOneAsync(account, only.Id));

        Assert.NotNull(await repo.FindAsync(only.Provider, only.Subject));
        Assert.Single(await repo.ListForAccountAsync(account));
    }

    [Fact]
    public async Task TryRemoveKeepingOneAsync_UnknownOrAnotherAccountsMethod_IsNotFound()
    {
        var repo = CreateRepository();
        var owner = Guid.NewGuid();
        var mine = Method(owner);
        var extra = Method(owner);
        await repo.TryAddAsync(mine);
        await repo.TryAddAsync(extra);

        Assert.Equal(RemoveSignInMethodOutcome.NotFound, await repo.TryRemoveKeepingOneAsync(owner, Guid.NewGuid()));
        Assert.Equal(RemoveSignInMethodOutcome.NotFound, await repo.TryRemoveKeepingOneAsync(Guid.NewGuid(), mine.Id));
        Assert.Equal(2, (await repo.ListForAccountAsync(owner)).Count);
    }

    [Fact]
    public async Task TryRemoveKeepingOneAsync_TwoConcurrentRemovalsOnATwoMethodAccount_LeaveExactlyOne()
    {
        for (var round = 0; round < 5; round++)
        {
            var repo = CreateRepository();
            var account = Guid.NewGuid();
            var a = Method(account, SignInProviders.Email, $"a-{Guid.NewGuid():N}");
            var b = Method(account, SignInProviders.Amazon, $"b-{Guid.NewGuid():N}");
            await repo.TryAddAsync(a);
            await repo.TryAddAsync(b);

            var outcomes = await Task.WhenAll(
                repo.TryRemoveKeepingOneAsync(account, a.Id),
                repo.TryRemoveKeepingOneAsync(account, b.Id));

            Assert.Equal(1, outcomes.Count(o => o == RemoveSignInMethodOutcome.Removed));
            Assert.Equal(1, outcomes.Count(o => o == RemoveSignInMethodOutcome.LastMethod));
            Assert.Single(await repo.ListForAccountAsync(account)); // never zero
        }
    }

    [Fact]
    public async Task DeleteAsync_OtherAccountsMethodOrUnknown_ReturnsFalseAndChangesNothing()
    {
        var repo = CreateRepository();
        var owner = Guid.NewGuid();
        var method = Method(owner, subject: "keep-1");
        await repo.TryAddAsync(method);

        Assert.False(await repo.DeleteAsync(Guid.NewGuid(), method.Id));
        Assert.False(await repo.DeleteAsync(owner, Guid.NewGuid()));
        Assert.NotNull(await repo.FindAsync(SignInProviders.Amazon, "keep-1"));
    }

    [Fact]
    public async Task DeleteAllForAccountAsync_RemovesEveryMethodOfThatAccountOnly()
    {
        var repo = CreateRepository();
        var accountId = Guid.NewGuid();
        var other = Guid.NewGuid();
        await repo.TryAddAsync(Method(accountId, subject: "a-1"));
        await repo.TryAddAsync(Method(accountId, SignInProviders.Email, "a-2"));
        await repo.TryAddAsync(Method(other, subject: "o-1"));

        await repo.DeleteAllForAccountAsync(accountId);

        Assert.Empty(await repo.ListForAccountAsync(accountId));
        Assert.Null(await repo.FindAsync(SignInProviders.Amazon, "a-1"));
        Assert.Null(await repo.FindAsync(SignInProviders.Email, "a-2"));
        Assert.Single(await repo.ListForAccountAsync(other));
        await repo.DeleteAllForAccountAsync(accountId); // idempotent
    }

    [Fact]
    public async Task ReassignAsync_MovesEveryMethodToTheTargetAccount()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        var m1 = Method(from, subject: "r-1");
        var m2 = Method(from, SignInProviders.Google, "r-2");
        var mine = Method(to, SignInProviders.Email, "r-3");
        await repo.TryAddAsync(m1);
        await repo.TryAddAsync(m2);
        await repo.TryAddAsync(mine);

        await repo.ReassignAsync(from, to);

        Assert.Empty(await repo.ListForAccountAsync(from));
        var moved = await repo.ListForAccountAsync(to);
        Assert.Equal(3, moved.Count);
        Assert.Equal(to, (await repo.FindAsync(SignInProviders.Amazon, "r-1"))!.UserAccountId);
        Assert.Equal(m1.Id, (await repo.FindAsync(SignInProviders.Amazon, "r-1"))!.Id);
        await repo.ReassignAsync(from, to); // idempotent
    }
}

public sealed class SqliteSignInMethodRepositoryContractTests : SignInMethodRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-contract-{Guid.NewGuid()}.db");
    protected override ISignInMethodRepository CreateRepository() => new SqliteSignInMethodRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { /* temp-file leak is harmless */ } }
}

public sealed class DynamoDbSignInMethodRepositoryContractTests : SignInMethodRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbSignInMethodRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override ISignInMethodRepository CreateRepository() => new DynamoDbSignInMethodRepository(_fixture.Provider);
}
