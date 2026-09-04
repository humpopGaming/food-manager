using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using SQLite;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteAlexaOAuthTokenRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteAlexaOAuthTokenRepository _sut;

    public SqliteAlexaOAuthTokenRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteAlexaOAuthTokenRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task IssueAsync_StoresHashedTokens_NotPlaintext()
    {
        var userAccountId = Guid.NewGuid();

        var issued = await _sut.IssueAsync(userAccountId);

        var db = new SQLiteAsyncConnection(_dbPath);
        var row = await db.Table<AlexaOAuthToken>()
            .Where(t => t.UserAccountId == userAccountId)
            .FirstAsync();

        Assert.NotEqual(issued.AccessToken, row.AccessTokenHash);
        Assert.NotEqual(issued.RefreshToken, row.RefreshTokenHash);
    }

    [Fact]
    public async Task FindByAccessTokenAsync_ValidToken_ReturnsMatchingRow()
    {
        var userAccountId = Guid.NewGuid();
        var issued = await _sut.IssueAsync(userAccountId);

        var found = await _sut.FindByAccessTokenAsync(issued.AccessToken);

        Assert.NotNull(found);
        Assert.Equal(userAccountId, found!.UserAccountId);
    }

    [Fact]
    public async Task FindByAccessTokenAsync_UnknownToken_ReturnsNull()
    {
        Assert.Null(await _sut.FindByAccessTokenAsync("not-a-real-token"));
    }

    [Fact]
    public async Task IssueAsync_ForAccountWithExistingActiveToken_RevokesPriorRow()
    {
        var userAccountId = Guid.NewGuid();
        var first = await _sut.IssueAsync(userAccountId);

        var second = await _sut.IssueAsync(userAccountId);

        Assert.Null(await _sut.FindByAccessTokenAsync(first.AccessToken));
        Assert.NotNull(await _sut.FindByAccessTokenAsync(second.AccessToken));
    }

    [Fact]
    public async Task RotateAccessTokenAsync_ValidRefreshToken_RotatesAccessTokenInPlace()
    {
        var userAccountId = Guid.NewGuid();
        var issued = await _sut.IssueAsync(userAccountId);

        var rotated = await _sut.RotateAccessTokenAsync(issued.RefreshToken);

        Assert.NotNull(rotated);
        Assert.NotEqual(issued.AccessToken, rotated!.Value.AccessToken);
        Assert.Null(await _sut.FindByAccessTokenAsync(issued.AccessToken));
        Assert.NotNull(await _sut.FindByAccessTokenAsync(rotated.Value.AccessToken));

        // Refresh token itself is unchanged — rotating the access token again with the
        // same refresh token must still work.
        var rotatedAgain = await _sut.RotateAccessTokenAsync(issued.RefreshToken);
        Assert.NotNull(rotatedAgain);
    }

    [Fact]
    public async Task RotateAccessTokenAsync_UnknownRefreshToken_ReturnsNull()
    {
        Assert.Null(await _sut.RotateAccessTokenAsync("not-a-real-refresh-token"));
    }

    [Fact]
    public async Task RotateAccessTokenAsync_RevokedRefreshToken_ReturnsNull()
    {
        var userAccountId = Guid.NewGuid();
        var issued = await _sut.IssueAsync(userAccountId);
        await _sut.RevokeAllForAccountAsync(userAccountId);

        Assert.Null(await _sut.RotateAccessTokenAsync(issued.RefreshToken));
    }

    [Fact]
    public async Task RevokeAllForAccountAsync_NothingLinked_IsIdempotent()
    {
        await _sut.RevokeAllForAccountAsync(Guid.NewGuid());
    }

    [Fact]
    public async Task RevokeAllForAccountAsync_RevokesActiveToken()
    {
        var userAccountId = Guid.NewGuid();
        var issued = await _sut.IssueAsync(userAccountId);

        await _sut.RevokeAllForAccountAsync(userAccountId);

        Assert.Null(await _sut.FindByAccessTokenAsync(issued.AccessToken));
    }

    [Fact]
    public async Task HasActiveTokenAsync_NoTokenIssued_ReturnsFalse()
    {
        Assert.False(await _sut.HasActiveTokenAsync(Guid.NewGuid()));
    }

    [Fact]
    public async Task HasActiveTokenAsync_ActiveToken_ReturnsTrue()
    {
        var userAccountId = Guid.NewGuid();
        await _sut.IssueAsync(userAccountId);

        Assert.True(await _sut.HasActiveTokenAsync(userAccountId));
    }

    [Fact]
    public async Task HasActiveTokenAsync_AccessTokenExpired_StillReturnsTrue()
    {
        // Amazon refreshes the access token lazily, so an un-revoked link routinely has a
        // long-expired AccessTokenExpiresAt. It is still linked.
        var userAccountId = Guid.NewGuid();
        await _sut.IssueAsync(userAccountId);

        var db = new SQLiteAsyncConnection(_dbPath);
        await db.ExecuteAsync(
            "UPDATE AlexaOAuthToken SET AccessTokenExpiresAt = ? WHERE UserAccountId = ?",
            DateTimeOffset.UtcNow.AddHours(-2), userAccountId);

        Assert.True(await _sut.HasActiveTokenAsync(userAccountId));
    }

    [Fact]
    public async Task HasActiveTokenAsync_RevokedToken_ReturnsFalse()
    {
        var userAccountId = Guid.NewGuid();
        await _sut.IssueAsync(userAccountId);
        await _sut.RevokeAllForAccountAsync(userAccountId);

        Assert.False(await _sut.HasActiveTokenAsync(userAccountId));
    }
}
