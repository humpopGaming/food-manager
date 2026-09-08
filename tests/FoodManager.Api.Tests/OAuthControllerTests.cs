using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class OAuthControllerTests
{
    private const string AlexaClientId = "alexa-client-id";
    private const string AlexaClientSecret = "alexa-client-secret";
    private const string GoogleClientId = "google-client-id";
    private const string ServerBaseUrl = "https://api.example.com";
    private const string AmazonRedirectUri = "https://pitangui.amazon.com/api/skill/link/vendor-1";

    private readonly Mock<IUserAccountRepository> _mockUserAccounts;
    private readonly Mock<IAuthorizationCodeRepository> _mockAuthorizationCodes;
    private readonly IPendingAuthorizationRepository _pendingAuthorizations;
    private readonly Mock<IAlexaOAuthTokenRepository> _mockAlexaTokens;
    private readonly Mock<IGoogleIdentityService> _mockGoogleIdentity;
    private readonly OAuthController _controller;

    public OAuthControllerTests()
    {
        _mockUserAccounts = new Mock<IUserAccountRepository>();
        _mockAuthorizationCodes = new Mock<IAuthorizationCodeRepository>();
        _pendingAuthorizations = new InMemoryPendingAuthorizationRepository();
        _mockAlexaTokens = new Mock<IAlexaOAuthTokenRepository>();
        _mockGoogleIdentity = new Mock<IGoogleIdentityService>();

        _controller = new OAuthController(
            _mockUserAccounts.Object,
            _mockAuthorizationCodes.Object,
            _pendingAuthorizations,
            _mockAlexaTokens.Object,
            _mockGoogleIdentity.Object,
            alexaClientId: AlexaClientId,
            alexaClientSecret: AlexaClientSecret,
            googleClientId: GoogleClientId,
            serverBaseUrl: ServerBaseUrl,
            logger: NullLogger<OAuthController>.Instance);

        // Token() reads Request.Headers (Authorization) unconditionally to check for HTTP
        // Basic auth, so every test needs an HttpContext even when it doesn't use Basic auth.
        _controller.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };
    }

    // ── GET /oauth/authorize ─────────────────────────────────────────────────

    [Fact]
    public async Task Authorize_UnknownClientId_Returns400NoRedirect()
    {
        var result = await _controller.Authorize("wrong-client", AmazonRedirectUri, "amazon-state");

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public async Task Authorize_UnrecognizedRedirectUri_Returns400NoRedirect()
    {
        var result = await _controller.Authorize(AlexaClientId, "https://evil.example.com/callback", "amazon-state");

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public async Task Authorize_ValidRequest_RedirectsToGoogleWithCorrelatedState()
    {
        var result = await _controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state");

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith("https://accounts.google.com/o/oauth2/v2/auth", redirect.Url);
        Assert.Contains($"client_id={GoogleClientId}", redirect.Url);
        Assert.Contains(Uri.EscapeDataString($"{ServerBaseUrl}/oauth/google-callback"), redirect.Url);
    }

    // ── GET /oauth/google-callback ───────────────────────────────────────────

    [Fact]
    public async Task GoogleCallback_ErrorParam_RedirectsToAmazonWithAccessDenied()
    {
        var authorizeResult = Assert.IsType<RedirectResult>(await _controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state"));
        var correlationId = ExtractGoogleState(authorizeResult.Url);

        var result = await _controller.GoogleCallback(code: null, state: correlationId, error: "access_denied");

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith(AmazonRedirectUri, redirect.Url);
        Assert.Contains("error=access_denied", redirect.Url);
        Assert.Contains("state=amazon-state", redirect.Url);
    }

    [Fact]
    public async Task GoogleCallback_Success_UpsertsAccountMintsCodeAndRedirectsToAmazon()
    {
        var authorizeResult = Assert.IsType<RedirectResult>(await _controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state"));
        var correlationId = ExtractGoogleState(authorizeResult.Url);

        _mockGoogleIdentity.Setup(g => g.ExchangeAuthorizationCodeAsync("google-code", $"{ServerBaseUrl}/oauth/google-callback"))
            .ReturnsAsync(("google-id-token", "google-access-token", (string?)"google-refresh-token"));
        _mockGoogleIdentity.Setup(g => g.ValidateIdTokenAsync("google-id-token"))
            .ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        var mintedCode = new AuthorizationCode { Code = "our-code", UserAccountId = account.Id, RedirectUri = AmazonRedirectUri };
        _mockAuthorizationCodes.Setup(a => a.GenerateAsync(account.Id, AmazonRedirectUri, null)).ReturnsAsync(mintedCode);

        var result = await _controller.GoogleCallback(code: "google-code", state: correlationId, error: null);

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith(AmazonRedirectUri, redirect.Url);
        Assert.Contains("code=our-code", redirect.Url);
        Assert.Contains("state=amazon-state", redirect.Url);
    }

    [Fact]
    public async Task GoogleCallback_UnknownState_Returns400()
    {
        var result = await _controller.GoogleCallback(code: "google-code", state: "not-a-real-correlation-id", error: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    // ── POST /oauth/token ─────────────────────────────────────────────────────

    [Fact]
    public async Task Token_AuthorizationCodeGrant_HappyPath_IssuesTokens()
    {
        var userAccountId = Guid.NewGuid();
        _mockAuthorizationCodes.Setup(a => a.RedeemAsync("valid-code")).ReturnsAsync(
            new AuthorizationCodeRedemptionResult(
                AuthorizationCodeRedemptionOutcome.Success,
                new AuthorizationCode { Code = "valid-code", UserAccountId = userAccountId, RedirectUri = AmazonRedirectUri }));
        _mockAlexaTokens.Setup(t => t.IssueAsync(userAccountId))
            .ReturnsAsync(("access-tok", "refresh-tok", DateTimeOffset.UtcNow.AddHours(1)));

        var result = await _controller.Token(
            grant_type: "authorization_code", code: "valid-code", redirect_uri: AmazonRedirectUri,
            client_id: AlexaClientId, client_secret: AlexaClientSecret, refresh_token: null);

        var ok = Assert.IsType<OkObjectResult>(result);
        Assert.NotNull(ok.Value);
        _mockAlexaTokens.Verify(t => t.IssueAsync(userAccountId), Times.Once);
    }

    [Fact]
    public async Task Token_AuthorizationCodeGrant_ReusedOrExpiredCode_ReturnsInvalidGrant()
    {
        _mockAuthorizationCodes.Setup(a => a.RedeemAsync("bad-code")).ReturnsAsync(
            new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, null));

        var result = await _controller.Token(
            grant_type: "authorization_code", code: "bad-code", redirect_uri: AmazonRedirectUri,
            client_id: AlexaClientId, client_secret: AlexaClientSecret, refresh_token: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public async Task Token_AuthorizationCodeGrant_MismatchedRedirectUri_ReturnsInvalidGrant()
    {
        var userAccountId = Guid.NewGuid();
        _mockAuthorizationCodes.Setup(a => a.RedeemAsync("valid-code")).ReturnsAsync(
            new AuthorizationCodeRedemptionResult(
                AuthorizationCodeRedemptionOutcome.Success,
                new AuthorizationCode { Code = "valid-code", UserAccountId = userAccountId, RedirectUri = AmazonRedirectUri }));

        var result = await _controller.Token(
            grant_type: "authorization_code", code: "valid-code", redirect_uri: "https://layla.amazon.com/different",
            client_id: AlexaClientId, client_secret: AlexaClientSecret, refresh_token: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
        _mockAlexaTokens.Verify(t => t.IssueAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Token_RefreshTokenGrant_ValidToken_RotatesAccessToken()
    {
        _mockAlexaTokens.Setup(t => t.RotateAccessTokenAsync("valid-refresh"))
            .ReturnsAsync(("new-access-tok", DateTimeOffset.UtcNow.AddHours(1)));

        var result = await _controller.Token(
            grant_type: "refresh_token", code: null, redirect_uri: null,
            client_id: AlexaClientId, client_secret: AlexaClientSecret, refresh_token: "valid-refresh");

        Assert.IsType<OkObjectResult>(result);
    }

    [Fact]
    public async Task Token_RefreshTokenGrant_UnknownToken_ReturnsInvalidGrant()
    {
        _mockAlexaTokens.Setup(t => t.RotateAccessTokenAsync("bad-refresh"))
            .ReturnsAsync(((string AccessToken, DateTimeOffset AccessTokenExpiresAt)?)null);

        var result = await _controller.Token(
            grant_type: "refresh_token", code: null, redirect_uri: null,
            client_id: AlexaClientId, client_secret: AlexaClientSecret, refresh_token: "bad-refresh");

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public async Task Token_WrongClientSecret_ReturnsInvalidClient()
    {
        var result = await _controller.Token(
            grant_type: "authorization_code", code: "any", redirect_uri: AmazonRedirectUri,
            client_id: AlexaClientId, client_secret: "wrong-secret", refresh_token: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public async Task Token_ClientCredentialsViaHttpBasicAuth_IssuesTokens()
    {
        // Amazon's Alexa account-linking token calls authenticate via RFC 6749 §2.3.1 HTTP
        // Basic auth rather than form-encoded client_id/client_secret — this was the actual
        // production bug (form fields were always null for Amazon's real requests).
        var userAccountId = Guid.NewGuid();
        _mockAuthorizationCodes.Setup(a => a.RedeemAsync("valid-code")).ReturnsAsync(
            new AuthorizationCodeRedemptionResult(
                AuthorizationCodeRedemptionOutcome.Success,
                new AuthorizationCode { Code = "valid-code", UserAccountId = userAccountId, RedirectUri = AmazonRedirectUri }));
        _mockAlexaTokens.Setup(t => t.IssueAsync(userAccountId))
            .ReturnsAsync(("access-tok", "refresh-tok", DateTimeOffset.UtcNow.AddHours(1)));

        var basicAuthValue = Convert.ToBase64String(
            System.Text.Encoding.UTF8.GetBytes($"{AlexaClientId}:{AlexaClientSecret}"));
        var httpContext = new DefaultHttpContext();
        httpContext.Request.Headers.Authorization = $"Basic {basicAuthValue}";
        _controller.ControllerContext = new ControllerContext { HttpContext = httpContext };

        var result = await _controller.Token(
            grant_type: "authorization_code", code: "valid-code", redirect_uri: AmazonRedirectUri,
            client_id: null, client_secret: null, refresh_token: null);

        var ok = Assert.IsType<OkObjectResult>(result);
        Assert.NotNull(ok.Value);
        _mockAlexaTokens.Verify(t => t.IssueAsync(userAccountId), Times.Once);
    }

    [Fact]
    public async Task Token_WrongClientSecretViaHttpBasicAuth_ReturnsInvalidClient()
    {
        var basicAuthValue = Convert.ToBase64String(
            System.Text.Encoding.UTF8.GetBytes($"{AlexaClientId}:wrong-secret"));
        var httpContext = new DefaultHttpContext();
        httpContext.Request.Headers.Authorization = $"Basic {basicAuthValue}";
        _controller.ControllerContext = new ControllerContext { HttpContext = httpContext };

        var result = await _controller.Token(
            grant_type: "authorization_code", code: "any", redirect_uri: AmazonRedirectUri,
            client_id: null, client_secret: null, refresh_token: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    private static string ExtractGoogleState(string? redirectUrl)
    {
        var uri = new Uri(redirectUrl!);
        var query = System.Web.HttpUtility.ParseQueryString(uri.Query);
        return query["state"]!;
    }
}
