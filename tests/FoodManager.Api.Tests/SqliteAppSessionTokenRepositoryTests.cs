using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteAppSessionTokenRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteAppSessionTokenRepository _sut;

    public SqliteAppSessionTokenRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteAppSessionTokenRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task IssueAsync_ThenResolve_ReturnsAccount()
    {
        var accountId = Guid.NewGuid();

        var token = await _sut.IssueAsync(accountId);
        var resolved = await _sut.ResolveAccountAsync(token);

        Assert.NotEmpty(token);
        Assert.Equal(accountId, resolved);
    }

    [Fact]
    public async Task ResolveAccountAsync_UnknownToken_ReturnsNull()
    {
        Assert.Null(await _sut.ResolveAccountAsync("not-a-real-token"));
    }

    [Fact]
    public async Task RevokeAsync_RevokedTokenNeverAuthenticates()
    {
        var token = await _sut.IssueAsync(Guid.NewGuid());

        await _sut.RevokeAsync(token);

        Assert.Null(await _sut.ResolveAccountAsync(token));
    }

    [Fact]
    public async Task RevokeAsync_RevokesThisDeviceOnly()
    {
        var accountId = Guid.NewGuid();
        var deviceA = await _sut.IssueAsync(accountId);
        var deviceB = await _sut.IssueAsync(accountId);

        await _sut.RevokeAsync(deviceA);

        Assert.Null(await _sut.ResolveAccountAsync(deviceA));
        Assert.Equal(accountId, await _sut.ResolveAccountAsync(deviceB));
    }

    [Fact]
    public async Task IssueAsync_SameAccountAndDeviceId_RevokesThePriorTokenForThatDevice()
    {
        // Repeated polling from one device (e.g. tapping "Check connection" twice, or the
        // by-identity poll firing again on a later foreground) must not accumulate orphaned,
        // non-expiring live tokens for that same device.
        var accountId = Guid.NewGuid();
        var first = await _sut.IssueAsync(accountId, "device-1");

        var second = await _sut.IssueAsync(accountId, "device-1");

        Assert.Null(await _sut.ResolveAccountAsync(first));
        Assert.Equal(accountId, await _sut.ResolveAccountAsync(second));
    }

    [Fact]
    public async Task IssueAsync_SameAccountDifferentDeviceId_KeepsBothTokensLive()
    {
        var accountId = Guid.NewGuid();
        var deviceA = await _sut.IssueAsync(accountId, "device-1");

        var deviceB = await _sut.IssueAsync(accountId, "device-2");

        Assert.Equal(accountId, await _sut.ResolveAccountAsync(deviceA));
        Assert.Equal(accountId, await _sut.ResolveAccountAsync(deviceB));
    }

    [Fact]
    public async Task IssueAsync_NoDeviceIdSupplied_NeverRevokesPriorTokens()
    {
        // Preserves the pre-existing "one live token per device" model when the caller doesn't
        // supply a deviceId — the same multi-token-per-account shape RevokeAsync_RevokesThisDeviceOnly
        // above already relies on.
        var accountId = Guid.NewGuid();
        var first = await _sut.IssueAsync(accountId);

        var second = await _sut.IssueAsync(accountId);

        Assert.Equal(accountId, await _sut.ResolveAccountAsync(first));
        Assert.Equal(accountId, await _sut.ResolveAccountAsync(second));
    }

    [Fact]
    public async Task ResolveAccountAsync_HasNoExpirySemantics()
    {
        // No ExpiresAt column exists; a token resolves indefinitely until explicitly revoked.
        var accountId = Guid.NewGuid();
        var token = await _sut.IssueAsync(accountId);

        for (var i = 0; i < 3; i++)
            Assert.Equal(accountId, await _sut.ResolveAccountAsync(token));
    }
}
