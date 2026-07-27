using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SqliteAuthorizationCodeRepositoryTests : IDisposable
{
    private readonly string _dbPath;
    private readonly SqliteAuthorizationCodeRepository _sut;

    public SqliteAuthorizationCodeRepositoryTests()
    {
        _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
        _sut = new SqliteAuthorizationCodeRepository(_dbPath);
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    [Fact]
    public async Task GenerateAsync_PersistsUserAccountIdAndRedirectUri()
    {
        var userAccountId = Guid.NewGuid();

        var code = await _sut.GenerateAsync(userAccountId, "https://pitangui.amazon.com/callback");

        Assert.NotEmpty(code.Code);
        Assert.Equal(userAccountId, code.UserAccountId);
        Assert.Equal("https://pitangui.amazon.com/callback", code.RedirectUri);
        Assert.Null(code.RedeemedAt);
    }

    [Fact]
    public async Task RedeemAsync_FreshCode_Succeeds()
    {
        var userAccountId = Guid.NewGuid();
        var generated = await _sut.GenerateAsync(userAccountId, "https://pitangui.amazon.com/callback");

        var result = await _sut.RedeemAsync(generated.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.Success, result.Outcome);
        Assert.NotNull(result.Code);
        Assert.Equal(userAccountId, result.Code!.UserAccountId);
        Assert.NotNull(result.Code.RedeemedAt);
    }

    [Fact]
    public async Task RedeemAsync_AlreadyRedeemedCode_ReturnsAlreadyRedeemed()
    {
        var generated = await _sut.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback");
        await _sut.RedeemAsync(generated.Code);

        var second = await _sut.RedeemAsync(generated.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, second.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_ExpiredCode_ReturnsExpired()
    {
        var generated = await _sut.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback", TimeSpan.FromSeconds(-1));

        var result = await _sut.RedeemAsync(generated.Code);

        Assert.Equal(AuthorizationCodeRedemptionOutcome.Expired, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_UnknownCode_ReturnsNotFound()
    {
        var result = await _sut.RedeemAsync("not-a-real-code");

        Assert.Equal(AuthorizationCodeRedemptionOutcome.NotFound, result.Outcome);
    }

    [Fact]
    public async Task RedeemAsync_ConcurrentRedemptionAttempts_OnlyOneSucceeds()
    {
        var generated = await _sut.GenerateAsync(Guid.NewGuid(), "https://pitangui.amazon.com/callback");

        var attempts = await Task.WhenAll(
            _sut.RedeemAsync(generated.Code),
            _sut.RedeemAsync(generated.Code));

        Assert.Single(attempts, r => r.Outcome == AuthorizationCodeRedemptionOutcome.Success);
        Assert.Single(attempts, r => r.Outcome == AuthorizationCodeRedemptionOutcome.AlreadyRedeemed);
    }
}
