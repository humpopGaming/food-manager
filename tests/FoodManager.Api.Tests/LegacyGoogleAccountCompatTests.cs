using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using SQLite;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Compatibility proof for spec 030 (T006): an account created before sign-in methods
/// existed (a <c>GoogleSubject</c> and no <c>SignInMethod</c> row) is still reached by a Google ID
/// token on every Google path, keeping its Alexa link and session tokens. Uses the real SQLite
/// repositories end to end, so the lazy read-through is exercised rather than mocked.</summary>
public sealed class LegacyGoogleAccountCompatTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-legacy-{Guid.NewGuid()}.db");
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAlexaOAuthTokenRepository _alexaTokens;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly Mock<IGoogleIdentityService> _google = new();
    private Guid _legacyId;
    private string _legacySessionToken = string.Empty;

    public LegacyGoogleAccountCompatTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _alexaTokens = new SqliteAlexaOAuthTokenRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("legacy-sub", "old@example.com", "Old"));
    }

    public void Dispose()
    {
        try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { }
    }

    private async Task SeedLegacyAccountWithLinkAndSessionAsync()
    {
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        _legacyId = Guid.NewGuid();
        await db.InsertAsync(new UserAccount
        {
            Id = _legacyId, GoogleSubject = "legacy-sub", Email = "old@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow,
        });
        await _alexaTokens.IssueAsync(_legacyId);
        _legacySessionToken = await _sessions.IssueAsync(_legacyId, "device-1");
        Assert.Null(await _methods.FindAsync(SignInProviders.Google, "legacy-sub"));
    }

    private async Task AssertReachedAndKept()
    {
        var method = await _methods.FindAsync(SignInProviders.Google, "legacy-sub");
        Assert.Equal(_legacyId, method!.UserAccountId);
        Assert.True(await _alexaTokens.HasActiveTokenAsync(_legacyId));
        Assert.Equal(_legacyId, await _sessions.ResolveAccountAsync(_legacySessionToken));
    }

    [Fact]
    public async Task LinkStatusPoll_ReachesPreFeatureGoogleAccount_AndKeepsItsAlexaLinkAndSessionTokens()
    {
        await SeedLegacyAccountWithLinkAndSessionAsync();
        var controller = new LinkStatusController(
            _sessions, _accounts, _alexaTokens, Mock.Of<IHouseholdRepository>(), _google.Object,
            NullLogger<LinkStatusController>.Instance);

        var result = await controller.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok" });

        var body = Assert.IsType<LinkStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.Equal("linked", body.Status);
        Assert.True(body.AlexaLinked);
        await AssertReachedAndKept();
    }

    [Fact]
    public async Task UsersMe_ReachesPreFeatureGoogleAccount_AndKeepsItsAlexaLinkAndSessionTokens()
    {
        await SeedLegacyAccountWithLinkAndSessionAsync();
        var controller = new UserAccountsController(
            _accounts, Mock.Of<IHouseholdRepository>(), Mock.Of<IMembershipRepository>(),
            Mock.Of<IHouseholdShoppingDataFactory>(), _google.Object, _alexaTokens,
            NullLogger<UserAccountsController>.Instance, _sessions);

        var result = await controller.GetStatus("id-tok");

        var body = Assert.IsType<UserStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.True(body.AlexaLinked);
        await AssertReachedAndKept();
    }

    [Fact]
    public async Task OAuthGoogleCallback_ReachesPreFeatureGoogleAccount_AndMintsTheCodeForIt()
    {
        await SeedLegacyAccountWithLinkAndSessionAsync();
        const string redirect = "https://pitangui.amazon.com/api/skill/link/vendor-1";
        var pending = new InMemoryPendingAuthorizationRepository();
        await pending.SaveAsync("corr-1", redirect, "amazon-state");
        _google.Setup(g => g.ExchangeAuthorizationCodeAsync("google-code", It.IsAny<string>()))
            .ReturnsAsync(("id-tok", "access", null));
        var codes = new SqliteAuthorizationCodeRepository(_dbPath);
        var binding = new LinkingSessionBinding("alexa-secret");
        var controller = new OAuthController(
            _accounts, codes, pending, _alexaTokens, _google.Object,
            "alexa-client", "alexa-secret", "google-client", "https://api.example.com",
            binding, NullLogger<OAuthController>.Instance);
        controller.ControllerContext = new Microsoft.AspNetCore.Mvc.ControllerContext { HttpContext = new Microsoft.AspNetCore.Http.DefaultHttpContext() };
        LinkingBrowser.Hold(controller, binding, "corr-1");

        var result = await controller.GoogleCallback("google-code", "corr-1", null);

        var redirectResult = Assert.IsType<RedirectResult>(result);
        var code = Uri.UnescapeDataString(redirectResult.Url.Split("code=")[1].Split('&')[0]);
        var redeemed = await codes.RedeemAsync(code);
        Assert.Equal(_legacyId, redeemed.Code!.UserAccountId);
        await AssertReachedAndKept();
    }
}
