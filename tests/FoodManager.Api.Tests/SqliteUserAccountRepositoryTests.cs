using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteUserAccountRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteUserAccountRepository _sut;

    public SqliteUserAccountRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteUserAccountRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task GetOrCreateByGoogleSubjectAsync_UnknownSubject_CreatesNewAccount()
    {
        var account = await _sut.GetOrCreateByGoogleSubjectAsync("sub-1", "a@example.com", "Alice");

        Assert.NotEqual(Guid.Empty, account.Id);
        Assert.Equal("sub-1", account.GoogleSubject);
        Assert.Equal("a@example.com", account.Email);
        Assert.Equal("Alice", account.Name);
        Assert.Null(account.DesignatedHouseholdId);
    }

    [Fact]
    public async Task GetOrCreateByGoogleSubjectAsync_KnownSubject_ReturnsSameAccountAndUpdatesProfile()
    {
        var first = await _sut.GetOrCreateByGoogleSubjectAsync("sub-1", "old@example.com", "Old Name");

        var second = await _sut.GetOrCreateByGoogleSubjectAsync("sub-1", "new@example.com", "New Name");

        Assert.Equal(first.Id, second.Id);
        Assert.Equal("sub-1", second.GoogleSubject);
        Assert.Equal("new@example.com", second.Email);
        Assert.Equal("New Name", second.Name);
    }

    [Fact]
    public async Task GetByIdAsync_UnknownId_ReturnsNull()
    {
        Assert.Null(await _sut.GetByIdAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task SetDesignatedHouseholdAsync_SetsAndOverwritesDesignation()
    {
        var account = await _sut.GetOrCreateByGoogleSubjectAsync("sub-1", "a@example.com", "Alice");
        var householdId = Guid.NewGuid();

        await _sut.SetDesignatedHouseholdAsync(account.Id, householdId);
        var afterFirst = await _sut.GetByIdAsync(account.Id);
        Assert.Equal(householdId, afterFirst!.DesignatedHouseholdId);

        var secondHouseholdId = Guid.NewGuid();
        await _sut.SetDesignatedHouseholdAsync(account.Id, secondHouseholdId);
        var afterSecond = await _sut.GetByIdAsync(account.Id);
        Assert.Equal(secondHouseholdId, afterSecond!.DesignatedHouseholdId);
    }
}
