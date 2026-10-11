using System.Security.Cryptography;
using System.Text;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace FoodManager.Api.Tests;

internal sealed class FakeWebProvider : IWebIdentityProvider
{
    public FakeWebProvider(string name, bool configured = true) { Name = name; IsConfigured = configured; }
    public string Name { get; }
    public bool IsConfigured { get; }
    public WebIdentity Identity { get; set; } = new("subject-1", "p@example.com", "Pat");
    public bool Fail { get; set; }
    public List<string> Codes { get; } = [];
    public List<ProviderFlow?> Flows { get; } = [];
    public ProviderFlow? LastAuthorizeFlow { get; private set; }

    public string BuildAuthorizeUrl(string state, string redirectUri, ProviderFlow flow)
    {
        LastAuthorizeFlow = flow;
        return $"https://provider.example/{Name}/authorize?state={Uri.EscapeDataString(state)}&redirect_uri={Uri.EscapeDataString(redirectUri)}&code_challenge={flow.CodeChallenge}";
    }

    public Task<WebIdentity> ExchangeCodeAsync(string code, string redirectUri, ProviderFlow? flow, CancellationToken cancellationToken = default)
    {
        Flows.Add(flow);
        Codes.Add(code);
        return Fail ? throw new WebIdentityException("simulated") : Task.FromResult(Identity);
    }
}

public sealed class WebAuthControllerTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-webauthc-{Guid.NewGuid()}.db");
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly SqliteWebAuthRepository _web;
    private readonly InMemoryPendingAuthorizationRepository _pending = new();
    private readonly SqliteAuthorizationCodeRepository _codes;
    private readonly FakeWebProvider _microsoft = new("microsoft");
    private readonly FakeWebProvider _amazon = new("amazon");
    private readonly FakeWebProvider _unconfigured = new("unconfigured", configured: false);
    private readonly WebAuthController _sut;
    private readonly LinkingSessionBinding _binding = new("alexa-secret");

    public WebAuthControllerTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _web = new SqliteWebAuthRepository(_dbPath);
        _codes = new SqliteAuthorizationCodeRepository(_dbPath);
        _sut = new WebAuthController(
            [_microsoft, _amazon, _unconfigured], _web,
            new SignInService(_accounts, _sessions, new SignInMethodService(_methods)),
            _accounts, _pending, new AlexaLinkCompletion(_codes), _binding,
            new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Server:BaseUrl"] = "https://api.example.com" }).Build(),
            NullLogger<WebAuthController>.Instance)
        {
            ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() },
        };
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private static (string Verifier, string Challenge) Pkce()
    {
        var verifier = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var challenge = Convert.ToBase64String(SHA256.HashData(Encoding.ASCII.GetBytes(verifier))).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        return (verifier, challenge);
    }

    private static string StateOf(string location) => System.Web.HttpUtility.ParseQueryString(new Uri(location).Query)["state"]!;

    private async Task<string> StartAsync(string provider, string challenge)
    {
        var started = await _sut.Start(provider, "app", challenge);
        return StateOf(Assert.IsType<RedirectResult>(started).Url);
    }

    private static string QueryOf(RedirectResult r, string key) => System.Web.HttpUtility.ParseQueryString(new Uri(r.Url).Query)[key]!;

    // ── GET /auth/web/{provider}/start ──────────────────────────────────────

    [Fact]
    public async Task Start_StoresStateAndRedirectsToTheProvider_WithTheServerCallback()
    {
        var (_, challenge) = Pkce();

        var result = await _sut.Start("microsoft", "app", challenge);

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith("https://provider.example/microsoft/authorize", redirect.Url);
        Assert.Contains(Uri.EscapeDataString("https://api.example.com/auth/web/microsoft/callback"), redirect.Url);
        var stored = await _web.ConsumeStateAsync(StateOf(redirect.Url));
        Assert.Equal("app", stored!.Purpose);
        Assert.Equal(challenge, stored.CodeChallenge);
        Assert.Null(stored.AlexaCorrelationId);
    }

    [Fact]
    public async Task Start_SendsTheProviderAPkceChallenge_AndKeepsTheVerifierAndNonceServerSide()
    {
        var (_, challenge) = Pkce();

        var redirect = Assert.IsType<RedirectResult>(await _sut.Start("microsoft", "app", challenge));

        var flow = _microsoft.LastAuthorizeFlow!;
        Assert.Contains($"code_challenge={flow.CodeChallenge}", redirect.Url);
        var stored = await _web.ConsumeStateAsync(StateOf(redirect.Url));
        Assert.Equal(flow.CodeVerifier, stored!.ProviderCodeVerifier);
        Assert.Equal(flow.Nonce, stored.ProviderNonce);
        Assert.DoesNotContain(flow.CodeVerifier, redirect.Url); // the verifier never leaves the server
    }

    [Fact]
    public async Task Callback_RedeemsTheCodeWithTheVerifierAndNonceStoredAtStart()
    {
        var (_, challenge) = Pkce();
        var state = await StartAsync("microsoft", challenge);
        var started = _microsoft.LastAuthorizeFlow!;

        await _sut.Callback("microsoft", "provider-code", state, null);

        var redeemed = Assert.Single(_microsoft.Flows);
        Assert.Equal(started, redeemed);
    }

    [Fact]
    public async Task Start_ProviderNotConfigured_Is503ProviderUnavailable()
    {
        var result = await _sut.Start("unconfigured", "app", Pkce().Challenge);

        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(503, obj.StatusCode);
        Assert.Equal("provider_unavailable", obj.Value!.GetType().GetProperty("error")!.GetValue(obj.Value));
    }

    [Fact]
    public async Task Start_UnknownProvider_Is404()
    {
        Assert.IsType<NotFoundResult>(await _sut.Start("facebook", "app", Pkce().Challenge));
    }

    [Fact]
    public async Task Start_WithoutAPkceChallenge_Is400()
    {
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Start("amazon", "app", null)).StatusCode);
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Start("amazon", "app", "short")).StatusCode);
    }

    // ── GET /auth/web/{provider}/callback ───────────────────────────────────

    [Fact]
    public async Task Callback_CreatesAHandoffAndRedirectsToTheAppScheme()
    {
        var (_, challenge) = Pkce();
        var state = await StartAsync("amazon", challenge);
        _amazon.Identity = new WebIdentity("amzn-user", "a@example.com", "Amy");

        var result = await _sut.Callback("amazon", "provider-code", state, null);

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith("com.humpopgaming.foodmanager.auth://callback?handoff=", redirect.Url);
        Assert.Equal(new[] { "provider-code" }, _amazon.Codes);
        var handoff = await _web.ConsumeHandoffAsync(QueryOf(redirect, "handoff"));
        Assert.Equal(new WebAuthHandoff("amazon", "amzn-user", "a@example.com", "Amy", challenge), handoff);
    }

    [Theory]
    [InlineData("access_denied", null)]
    [InlineData(null, null)]
    public async Task Callback_ProviderErrorOrNoCode_RedirectsWithErrorCancelled(string? error, string? code)
    {
        var state = await StartAsync("microsoft", Pkce().Challenge);

        var result = await _sut.Callback("microsoft", code, state, error);

        Assert.Equal("com.humpopgaming.foodmanager.auth://callback?error=cancelled", Assert.IsType<RedirectResult>(result).Url);
        Assert.Empty(_microsoft.Codes);
    }

    [Fact]
    public async Task Callback_WhenTheExchangeFails_RedirectsWithErrorFailed()
    {
        var state = await StartAsync("microsoft", Pkce().Challenge);
        _microsoft.Fail = true;

        var result = await _sut.Callback("microsoft", "c", state, null);

        Assert.Equal("com.humpopgaming.foodmanager.auth://callback?error=failed", Assert.IsType<RedirectResult>(result).Url);
    }

    [Fact]
    public async Task Callback_UnknownOrReusedState_Is400()
    {
        var state = await StartAsync("microsoft", Pkce().Challenge);
        await _sut.Callback("microsoft", "c", state, null);

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Callback("microsoft", "c", state, null)).StatusCode);
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Callback("microsoft", "c", "never-issued", null)).StatusCode);
    }

    // ── POST /auth/handoff ──────────────────────────────────────────────────

    private async Task<string> HandoffFor(string challenge, string provider = "microsoft", string subject = "ms-subject")
    {
        var state = await StartAsync(provider, challenge);
        (provider == "microsoft" ? _microsoft : _amazon).Identity = new WebIdentity(subject, "p@example.com", "Pat");
        var redirect = Assert.IsType<RedirectResult>(await _sut.Callback(provider, "c", state, null));
        return QueryOf(redirect, "handoff");
    }

    [Fact]
    public async Task Handoff_WithTheMatchingVerifier_SignsInAndReturnsASessionToken()
    {
        var (verifier, challenge) = Pkce();
        var handoff = await HandoffFor(challenge);

        var result = await _sut.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier, DeviceId = "dev-1" });

        var body = Assert.IsType<SignInResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.True(body.Created);
        Assert.Equal("microsoft", Assert.Single(body.Account.Methods).Provider);
        Assert.NotNull(await _sessions.ResolveAccountAsync(body.SessionToken));
        Assert.NotNull(await _methods.FindAsync("microsoft", "ms-subject"));
    }

    [Fact]
    public async Task Handoff_IsSingleUse()
    {
        var (verifier, challenge) = Pkce();
        var handoff = await HandoffFor(challenge);
        await _sut.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier });

        var again = await _sut.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier });

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(again).StatusCode);
    }

    [Fact]
    public async Task Handoff_WithAWrongVerifier_IsRefused_AndTheHandoffIsBurnt()
    {
        var (verifier, challenge) = Pkce();
        var handoff = await HandoffFor(challenge);

        var wrong = await _sut.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = Pkce().Verifier });
        var rightAfter = await _sut.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier });

        var bad = Assert.IsAssignableFrom<ObjectResult>(wrong);
        Assert.Equal(400, bad.StatusCode);
        Assert.Equal("handoff_invalid", bad.Value!.GetType().GetProperty("error")!.GetValue(bad.Value));
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(rightAfter).StatusCode);
    }

    [Fact]
    public async Task Handoff_AfterTwoMinutes_IsRefused()
    {
        var (verifier, challenge) = Pkce();
        var expired = await _web.SaveHandoffAsync(new WebAuthHandoff("amazon", "s", null, null, challenge), TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        var result = await _sut.Handoff(new HandoffRequest { Handoff = expired, CodeVerifier = verifier });

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }

    [Fact]
    public async Task Handoff_MissingFields_Are400()
    {
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Handoff(new HandoffRequest())).StatusCode);
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Handoff(new HandoffRequest { Handoff = "x" })).StatusCode);
    }

    [Fact]
    public async Task SameProviderSubject_SignsInToTheSameAccountEachTime()
    {
        var (v1, c1) = Pkce();
        var (v2, c2) = Pkce();
        var first = Assert.IsType<SignInResponse>(Assert.IsType<OkObjectResult>(
            await _sut.Handoff(new HandoffRequest { Handoff = await HandoffFor(c1, "amazon", "amzn-same"), CodeVerifier = v1 })).Value);
        var second = Assert.IsType<SignInResponse>(Assert.IsType<OkObjectResult>(
            await _sut.Handoff(new HandoffRequest { Handoff = await HandoffFor(c2, "amazon", "amzn-same"), CodeVerifier = v2 })).Value);

        Assert.False(second.Created);
        Assert.Equal(await _sessions.ResolveAccountAsync(first.SessionToken), await _sessions.ResolveAccountAsync(second.SessionToken));
    }

    // ── purpose=alexa (the Alexa linking page) ─────────────────────────────────

    private const string AmazonRedirect = "https://pitangui.amazon.com/api/skill/link/vendor-1";

    private async Task<string> PendingAsync(string amazonState = "amazon-state")
    {
        var id = Guid.NewGuid().ToString("N");
        await _pending.SaveAsync(id, AmazonRedirect, amazonState);
        LinkingBrowser.Hold(_sut, _binding, id); // the browser that started this linking session
        return id;
    }

    private async Task<string> AlexaStateAsync(string provider, string pending)
    {
        var started = await _sut.Start(provider, "alexa", null, pending);
        return StateOf(Assert.IsType<RedirectResult>(started).Url);
    }

    [Fact]
    public async Task AlexaStart_StoresTheCorrelationIdInTheState_AndRedirectsToTheProvider()
    {
        var pending = await PendingAsync();

        var started = await _sut.Start("amazon", "alexa", null, pending);

        var redirect = Assert.IsType<RedirectResult>(started);
        Assert.StartsWith("https://provider.example/amazon/authorize", redirect.Url);
        var stored = await _web.ConsumeStateAsync(StateOf(redirect.Url));
        Assert.Equal("alexa", stored!.Purpose);
        Assert.Equal(pending, stored.AlexaCorrelationId);
        Assert.NotNull(stored.ProviderCodeVerifier);
        Assert.NotNull(await _pending.PeekAsync(pending)); // start does not consume it
    }

    [Fact]
    public async Task AlexaStart_FromAnotherBrowser_Is400_AndStoresNoState()
    {
        var pending = await PendingAsync();
        var stranger = new WebAuthController(
            [_microsoft, _amazon], _web, new SignInService(_accounts, _sessions, new SignInMethodService(_methods)),
            _accounts, _pending, new AlexaLinkCompletion(_codes), _binding,
            new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Server:BaseUrl"] = "https://api.example.com" }).Build(),
            NullLogger<WebAuthController>.Instance)
        { ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() } };

        var started = await stranger.Start("amazon", "alexa", null, pending);

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(started).StatusCode);
        Assert.NotNull(await _pending.PeekAsync(pending));
    }

    [Fact]
    public async Task AlexaCallback_FromAnotherBrowser_Is400_DoesNotMintACode_AndKeepsTheSession()
    {
        var pending = await PendingAsync();
        var state = await AlexaStateAsync("amazon", pending); // started in the right browser...
        _amazon.Identity = new WebIdentity("amzn-victim", "v@example.com", "Vic");
        var stranger = new WebAuthController(
            [_microsoft, _amazon], _web, new SignInService(_accounts, _sessions, new SignInMethodService(_methods)),
            _accounts, _pending, new AlexaLinkCompletion(_codes), _binding,
            new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Server:BaseUrl"] = "https://api.example.com" }).Build(),
            NullLogger<WebAuthController>.Instance)
        { ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() } };

        var result = await stranger.Callback("amazon", "provider-code", state, null); // ...but finished in another one

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
        Assert.NotNull(await _pending.PeekAsync(pending));
        Assert.Empty(_amazon.Codes); // never even exchanged the code
        Assert.Null(await _methods.FindAsync("amazon", "amzn-victim"));
    }

    [Fact]
    public async Task AlexaStart_WithoutALivePendingAuthorization_Is400()
    {
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Start("amazon", "alexa", null, null)).StatusCode);
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.Start("amazon", "alexa", null, "expired")).StatusCode);
    }

    [Fact]
    public async Task AlexaCallback_ResolvesTheAccount_MintsTheCodeAndRedirectsToAmazonWithTheOriginalState()
    {
        var pending = await PendingAsync("amazon-state-9");
        var state = await AlexaStateAsync("amazon", pending);
        _amazon.Identity = new WebIdentity("amzn-alexa-user", "a@example.com", "Amy");

        var result = await _sut.Callback("amazon", "provider-code", state, null);

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith($"{AmazonRedirect}?code=", redirect.Url);
        Assert.Contains("state=amazon-state-9", redirect.Url);
        var accountId = (await _methods.FindAsync("amazon", "amzn-alexa-user"))!.UserAccountId;
        var code = Uri.UnescapeDataString(redirect.Url.Split("code=")[1].Split('&')[0]);
        var redeemed = await _codes.RedeemAsync(code);
        Assert.Equal(accountId, redeemed.Code!.UserAccountId);
        Assert.Equal(AmazonRedirect, redeemed.Code.RedirectUri);
        Assert.Null(await _pending.PeekAsync(pending)); // consumed: single use
    }

    [Fact]
    public async Task AlexaCallback_ForAnExistingMethod_ReachesTheSameAccount()
    {
        _microsoft.Identity = new WebIdentity("ms-same", null, null);
        var first = Assert.IsType<RedirectResult>(await _sut.Callback("microsoft", "c", await AlexaStateAsync("microsoft", await PendingAsync()), null));
        var second = Assert.IsType<RedirectResult>(await _sut.Callback("microsoft", "c", await AlexaStateAsync("microsoft", await PendingAsync()), null));

        async Task<Guid> AccountOf(RedirectResult r) =>
            (await _codes.RedeemAsync(Uri.UnescapeDataString(r.Url.Split("code=")[1].Split('&')[0]))).Code!.UserAccountId;
        Assert.Equal(await AccountOf(first), await AccountOf(second));
    }

    [Fact]
    public async Task AlexaCallback_ProviderErrorOrFailedExchange_SendsAmazonAccessDenied()
    {
        var declined = await _sut.Callback("amazon", null, await AlexaStateAsync("amazon", await PendingAsync("s1")), "access_denied");
        _microsoft.Fail = true;
        var failed = await _sut.Callback("microsoft", "c", await AlexaStateAsync("microsoft", await PendingAsync("s2")), null);

        var d = Assert.IsType<RedirectResult>(declined);
        Assert.StartsWith($"{AmazonRedirect}?error=access_denied", d.Url);
        Assert.Contains("state=s1", d.Url);
        var f = Assert.IsType<RedirectResult>(failed);
        Assert.StartsWith($"{AmazonRedirect}?error=access_denied", f.Url);
        Assert.Contains("state=s2", f.Url);
    }

    [Fact]
    public async Task AlexaCallback_WhenThePendingAuthorizationIsGone_Is400()
    {
        var pending = await PendingAsync();
        var state = await AlexaStateAsync("amazon", pending);
        await _pending.ConsumeAsync(pending);

        var result = await _sut.Callback("amazon", "c", state, null);

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }
}
