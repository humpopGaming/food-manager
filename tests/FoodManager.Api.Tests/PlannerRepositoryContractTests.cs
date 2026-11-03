using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class PlannerRepositoryContractTests
{
    protected abstract IPlannerRepository CreateRepository();

    [Fact]
    public async Task Get_WhenNothingSaved_ReturnsNull()
    {
        Assert.Null(await CreateRepository().GetAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task Save_ThenGet_ReturnsTheDocumentAndRevision1()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();

        var saved = await repo.SaveAsync(me, "{\"entries\":[1,2,3]}", 0);
        var got = await repo.GetAsync(me);

        Assert.Equal(1, saved.Revision);
        Assert.NotNull(got);
        Assert.Equal("{\"entries\":[1,2,3]}", got!.Json);
        Assert.Equal(1, got.Revision);
    }

    [Fact]
    public async Task Save_WithTheCurrentRevision_ReplacesAndIncrements()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        await repo.SaveAsync(me, "{\"v\":1}", 0);

        var second = await repo.SaveAsync(me, "{\"v\":2}", 1);

        Assert.Equal(2, second.Revision);
        Assert.Equal("{\"v\":2}", (await repo.GetAsync(me))!.Json);
    }

    [Fact]
    public async Task Save_WithAStaleRevision_Conflicts_AndChangesNothing()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        await repo.SaveAsync(me, "{\"v\":1}", 0);
        await repo.SaveAsync(me, "{\"v\":2}", 1);

        var ex = await Assert.ThrowsAsync<PlannerConflictException>(() => repo.SaveAsync(me, "{\"v\":3}", 1));

        Assert.Equal(2, ex.CurrentRevision);
        Assert.Equal("{\"v\":2}", (await repo.GetAsync(me))!.Json);
    }

    [Fact]
    public async Task Save_AsFirstWriteTwice_SecondConflicts()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        await repo.SaveAsync(me, "{}", 0);

        await Assert.ThrowsAsync<PlannerConflictException>(() => repo.SaveAsync(me, "{}", 0));
    }

    [Fact]
    public async Task Accounts_AreIndependent()
    {
        var repo = CreateRepository();
        var a = Guid.NewGuid();
        var b = Guid.NewGuid();
        await repo.SaveAsync(a, "{\"who\":\"a\"}", 0);
        await repo.SaveAsync(b, "{\"who\":\"b\"}", 0);

        Assert.Equal("{\"who\":\"a\"}", (await repo.GetAsync(a))!.Json);
        Assert.Equal("{\"who\":\"b\"}", (await repo.GetAsync(b))!.Json);
    }

    [Fact]
    public async Task DeleteForAccount_RemovesIt_IsIdempotent_AndLeavesOthers()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        var other = Guid.NewGuid();
        await repo.SaveAsync(me, "{}", 0);
        await repo.SaveAsync(other, "{}", 0);

        await repo.DeleteForAccountAsync(me);
        await repo.DeleteForAccountAsync(me);

        Assert.Null(await repo.GetAsync(me));
        Assert.NotNull(await repo.GetAsync(other));
    }

    [Fact]
    public async Task Reassign_MovesTheDocument_WhenTheTargetHasNone()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        await repo.SaveAsync(from, "{\"from\":true}", 0);

        await repo.ReassignAccountAsync(from, to);
        await repo.ReassignAccountAsync(from, to); // idempotent

        Assert.Equal("{\"from\":true}", (await repo.GetAsync(to))!.Json);
        Assert.Null(await repo.GetAsync(from));
    }

    [Fact]
    public async Task Reassign_KeepsTheTargetsDocument_WhenItHasOne()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        await repo.SaveAsync(from, "{\"from\":true}", 0);
        await repo.SaveAsync(to, "{\"to\":true}", 0);

        await repo.ReassignAccountAsync(from, to);

        Assert.Equal("{\"to\":true}", (await repo.GetAsync(to))!.Json);
        Assert.Null(await repo.GetAsync(from));
    }
}

public sealed class SqlitePlannerRepositoryContractTests : PlannerRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
    protected override IPlannerRepository CreateRepository() => new SqlitePlannerRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbPlannerRepositoryContractTests : PlannerRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbPlannerRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IPlannerRepository CreateRepository() => new DynamoDbPlannerRepository(_fixture.Provider);
}
