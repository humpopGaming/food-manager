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
    private readonly LinkingSessionBinding _binding = new(AlexaClientSecret);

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
            binding: _binding,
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
    public async Task Authorize_ValidRequest_ReturnsTheChooserPage_WithEveryConfiguredMethodInOrder()
    {
        var controller = ControllerWith(
            [new FakeWebProvider("amazon"), new FakeWebProvider("microsoft")], EmailService(configured: true));

        var result = await controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state");

        var content = Assert.IsType<ContentResult>(result);
        Assert.Equal(200, content.StatusCode);
        Assert.StartsWith("text/html", content.ContentType);
        var html = content.Content!;
        var order = new[] { "data-option=\"amazon\"", "data-option=\"google\"", "data-option=\"microsoft\"", "data-option=\"email\"" }
            .Select(o => html.IndexOf(o, StringComparison.Ordinal)).ToArray();
        Assert.All(order, i => Assert.True(i >= 0));
        Assert.Equal(order.OrderBy(i => i), order);
    }

    [Fact]
    public async Task Authorize_ChooserLinksAllCarryTheSamePendingCorrelationId()
    {
        var controller = ControllerWith(
            [new FakeWebProvider("amazon"), new FakeWebProvider("microsoft")], EmailService(configured: true));

        var html = Assert.IsType<ContentResult>(await controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state")).Content!;

        var pending = System.Text.RegularExpressions.Regex.Matches(html, "pending=([0-9a-f]{32})")
            .Select(m => m.Groups[1].Value).Distinct().ToList();
        var correlationId = Assert.Single(pending);
        Assert.Contains($"/auth/web/amazon/start?purpose=alexa&amp;pending={correlationId}", html);
        Assert.Contains($"/oauth/google-start?pending={correlationId}", html);
        Assert.Contains($"/auth/web/microsoft/start?purpose=alexa&amp;pending={correlationId}", html);
        Assert.Contains($"/oauth/email?pending={correlationId}", html);
        // The stashed hand-off is intact for whichever method the user picks.
        Assert.NotNull(await _pendingAuthorizations.PeekAsync(correlationId));
    }

    [Fact]
    public async Task Authorize_AMethodThatIsNotConfigured_IsHidden()
    {
        var controller = ControllerWith(
            [new FakeWebProvider("amazon", configured: false), new FakeWebProvider("microsoft")], EmailService(configured: false));

        var html = Assert.IsType<ContentResult>(await controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state")).Content!;

        Assert.DoesNotContain("data-option=\"amazon\"", html);
        Assert.DoesNotContain("data-option=\"email\"", html);
        Assert.Contains("data-option=\"google\"", html);
        Assert.Contains("data-option=\"microsoft\"", html);
    }

    [Fact]
    public async Task Authorize_Page_IsNotCached_NotFramed_AndRunsNoScript()
    {
        var result = await _controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state");

        var content = Assert.IsType<ContentResult>(result);
        Assert.DoesNotContain("<script", content.Content!, StringComparison.OrdinalIgnoreCase);
        var headers = _controller.ControllerContext.HttpContext.Response.Headers;
        Assert.Equal("no-store", headers.CacheControl.ToString());
        Assert.Contains("frame-ancestors 'none'", headers["Content-Security-Policy"].ToString());
    }

    [Fact]
    public async Task GoogleStart_RedirectsToGoogleWithTheCorrelatedState()
    {
        var pending = await PendingFromAuthorizeAsync();

        var result = _controller.GoogleStart(pending);

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith("https://accounts.google.com/o/oauth2/v2/auth", redirect.Url);
        Assert.Contains($"client_id={GoogleClientId}", redirect.Url);
        Assert.Contains(Uri.EscapeDataString($"{ServerBaseUrl}/oauth/google-callback"), redirect.Url);
        Assert.Equal(pending, ExtractGoogleState(redirect.Url));
    }

    [Fact]
    public void GoogleStart_WithoutPending_Is400()
    {
        var result = _controller.GoogleStart(null);

        AssertExpiredRefusal(result);
    }

    // ── GET /oauth/google-callback ───────────────────────────────────────────

    [Fact]
    public async Task GoogleCallback_ErrorParam_RedirectsToAmazonWithAccessDenied()
    {
        var correlationId = await PendingFromAuthorizeAsync();

        var result = await _controller.GoogleCallback(code: null, state: correlationId, error: "access_denied");

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith(AmazonRedirectUri, redirect.Url);
        Assert.Contains("error=access_denied", redirect.Url);
        Assert.Contains("state=amazon-state", redirect.Url);
    }

    [Fact]
    public async Task GoogleCallback_Success_UpsertsAccountMintsCodeAndRedirectsToAmazon()
    {
        var correlationId = await PendingFromAuthorizeAsync();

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

        AssertExpiredRefusal(result);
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

    // ── The linking page's email option (spec 030 T031) ─────────────────────

    private readonly CapturingSender _emailSender = new();
    private readonly FakeClock _emailClock = new();

    private OAuthController EmailController(EmailCodeOptions? options = null)
    {
        var service = new EmailCodeService(
            new SqliteEmailCodeRepository(Path.Combine(Path.GetTempPath(), $"foodmgr-oauth-email-{Guid.NewGuid()}.db")),
            _emailSender, options ?? new EmailCodeOptions { HmacKey = "k" }, _emailClock, NullLogger<EmailCodeService>.Instance);
        return ControllerWith([], service);
    }

    private async Task<(OAuthController Controller, string Pending)> EmailFlowAsync(EmailCodeOptions? options = null)
    {
        var controller = EmailController(options);
        var html = Assert.IsType<ContentResult>(await controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state")).Content!;
        LinkingBrowser.HoldFromResponse(controller);
        return (controller, System.Text.RegularExpressions.Regex.Match(html, "pending=([0-9a-f]{32})").Groups[1].Value);
    }

    [Fact]
    public async Task EmailForm_ShowsTheAddressForm_ForALivePendingAuthorization()
    {
        var (controller, pending) = await EmailFlowAsync();

        var result = await controller.EmailForm(pending);

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("action=\"/oauth/email/send\"", content.Content);
        Assert.Contains($"value=\"{pending}\"", content.Content);
        Assert.Contains("type=\"email\"", content.Content);
    }

    [Fact]
    public async Task EmailForm_AndEverySubmit_RefuseAMissingOrExpiredPendingAuthorization()
    {
        var controller = EmailController();

        foreach (var result in new[]
        {
            await controller.EmailForm("nope"),
            await controller.EmailSend("nope", "a@example.com"),
            await controller.EmailVerify("nope", "a@example.com", "123456"),
        })
        {
            AssertExpiredRefusal(result);
        }
        Assert.Empty(_emailSender.Sent);
    }

    [Fact]
    public async Task EmailSend_SendsTheCode_AndShowsTheCodeForm_WithoutConsumingThePendingAuthorization()
    {
        var (controller, pending) = await EmailFlowAsync();

        var result = await controller.EmailSend(pending, " Alice@Example.com ", csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("action=\"/oauth/email/verify\"", content.Content);
        Assert.Contains("alice@example.com", content.Content, StringComparison.OrdinalIgnoreCase);
        var sent = Assert.Single(_emailSender.Sent);
        Assert.Equal("alice@example.com", sent.To);
        Assert.NotNull(await _pendingAuthorizations.PeekAsync(pending));
    }

    [Fact]
    public async Task EmailSend_DoubleSubmit_SendsOnlyOneEmail()
    {
        var (controller, pending) = await EmailFlowAsync();

        await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending));
        var again = await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending));

        Assert.Contains("action=\"/oauth/email/verify\"", Assert.IsType<ContentResult>(again).Content);
        Assert.Single(_emailSender.Sent);
    }

    [Fact]
    public async Task EmailSend_InvalidAddress_IsExplainedOnTheForm_AndNothingIsSent()
    {
        var (controller, pending) = await EmailFlowAsync();

        var invalid = Assert.IsType<ContentResult>(await controller.EmailSend(pending, "nope", csrf: _binding.FormToken(pending))).Content!;

        Assert.Contains("doesn&#39;t look like an email address", invalid);
        Assert.Contains("action=\"/oauth/email/send\"", invalid);
        Assert.Empty(_emailSender.Sent);
    }

    [Fact]
    public async Task EmailSend_TooSoonForTheSameAddress_RendersTheRateLimitMessageAsHtml()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending));
        // A second linking session for the same address, inside the 60 s cooldown.
        var html = Assert.IsType<ContentResult>(await controller.Authorize(AlexaClientId, AmazonRedirectUri, "s2")).Content!;
        var second = System.Text.RegularExpressions.Regex.Match(html, "pending=([0-9a-f]{32})").Groups[1].Value;
        LinkingBrowser.HoldFromResponse(controller);

        var result = await controller.EmailSend(second, "a@example.com", csrf: _binding.FormToken(second));

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("class=\"error\"", content.Content);
        Assert.Contains("Too many codes requested. Try again in", content.Content);
        Assert.Contains("action=\"/oauth/email/send\"", content.Content);
    }

    [Fact]
    public async Task EmailSend_Resend_InsideTheCooldown_StaysOnTheCodePageWithTheWaitMessage()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending));

        var result = await controller.EmailSend(pending, "a@example.com", resend: "1", csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result).Content!;
        Assert.Contains("Too many codes requested. Try again in", content);
        Assert.Contains("action=\"/oauth/email/verify\"", content);
        Assert.Single(_emailSender.Sent);
    }

    [Fact]
    public async Task EmailSend_Resend_AfterTheCooldown_SendsAgainAndShowsTheCodePage()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending));
        _emailClock.Advance(TimeSpan.FromSeconds(61));

        var result = await controller.EmailSend(pending, "a@example.com", resend: "1", csrf: _binding.FormToken(pending));

        Assert.Contains("action=\"/oauth/email/verify\"", Assert.IsType<ContentResult>(result).Content);
        Assert.Equal(2, _emailSender.Sent.Count);
    }

    [Fact]
    public async Task EmailVerify_RightCode_ResolvesTheAccountByEmailMethod_MintsTheCodeAndRedirectsToAmazon()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "alice@example.com", csrf: _binding.FormToken(pending));
        var account = new UserAccount { Id = Guid.NewGuid() };
        _mockUserAccounts.Setup(u => u.GetOrCreateBySignInAsync(
                SignInProviders.Email, SignInMethod.SubjectForEmail("alice@example.com"), "alice@example.com", null))
            .ReturnsAsync(account);
        _mockAuthorizationCodes.Setup(a => a.GenerateAsync(account.Id, AmazonRedirectUri, null))
            .ReturnsAsync(new AuthorizationCode { Code = "our-code", UserAccountId = account.Id, RedirectUri = AmazonRedirectUri });

        var result = await controller.EmailVerify(pending, "alice@example.com", _emailSender.Sent[0].Code, csrf: _binding.FormToken(pending));

        var redirect = Assert.IsType<RedirectResult>(result);
        Assert.StartsWith(AmazonRedirectUri, redirect.Url);
        Assert.Contains("code=our-code", redirect.Url);
        Assert.Contains("state=amazon-state", redirect.Url);
        Assert.Null(await _pendingAuthorizations.PeekAsync(pending));
    }

    [Fact]
    public async Task EmailVerify_WrongCode_ReRendersTheCodeFormWithTheError_AndKeepsThePendingAuthorization()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "alice@example.com", csrf: _binding.FormToken(pending));
        var wrong = _emailSender.Sent[0].Code == "000000" ? "111111" : "000000";

        var result = await controller.EmailVerify(pending, "alice@example.com", wrong, csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("isn&#39;t right. 4 tries left.", content.Content);
        Assert.Contains("action=\"/oauth/email/verify\"", content.Content);
        Assert.NotNull(await _pendingAuthorizations.PeekAsync(pending));
        _mockAuthorizationCodes.Verify(a => a.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<TimeSpan?>()), Times.Never);
    }

    [Fact]
    public async Task EmailVerify_WhenTheDailyWrongGuessBudgetIsSpent_SaysTryAgainTomorrowOrUseAnotherMethod()
    {
        var (controller, pending) = await EmailFlowAsync(new EmailCodeOptions { HmacKey = "k", MaxFailedVerifiesPerAddressPerDay = 1 });
        await controller.EmailSend(pending, "alice@example.com", csrf: _binding.FormToken(pending));
        var wrong = _emailSender.Sent[0].Code == "000000" ? "111111" : "000000";
        await controller.EmailVerify(pending, "alice@example.com", wrong, csrf: _binding.FormToken(pending));

        var result = await controller.EmailVerify(pending, "alice@example.com", _emailSender.Sent[0].Code, csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("Too many tries. Try again tomorrow, or use another sign-in method.", content.Content);
        Assert.DoesNotContain("Try again in", content.Content);
        Assert.NotNull(await _pendingAuthorizations.PeekAsync(pending));
    }

    [Fact]
    public async Task EmailVerify_ExpiredCode_OffersToSendANewOne()
    {
        var (controller, pending) = await EmailFlowAsync();
        await controller.EmailSend(pending, "alice@example.com", csrf: _binding.FormToken(pending));
        var code = _emailSender.Sent[0].Code;
        _emailClock.Advance(TimeSpan.FromMinutes(11));

        var result = await controller.EmailVerify(pending, "alice@example.com", code, csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result);
        Assert.Contains("That code has expired. Send a new one.", content.Content);
        Assert.Contains("action=\"/oauth/email/send\"", content.Content);
    }

    [Fact]
    public async Task EmailPages_EncodeWhatTheUserTyped()
    {
        var (controller, pending) = await EmailFlowAsync();

        var result = await controller.EmailSend(pending, "\"><script>alert(1)</script>@example.com", csrf: _binding.FormToken(pending));

        var content = Assert.IsType<ContentResult>(result).Content!;
        Assert.DoesNotContain("<script>", content, StringComparison.OrdinalIgnoreCase);
    }

    // ── Browser binding of the linking session (spec 030 review finding) ────────

    [Fact]
    public async Task Authorize_BindsTheSessionToTheBrowser_WithAHostPrefixedSecureHttpOnlyLaxCookie()
    {
        var pending = await PendingFromAuthorizeAsync();

        var setCookie = _controller.ControllerContext.HttpContext.Response.Headers.SetCookie.ToString();
        Assert.StartsWith("__Host-fm_link_", LinkingSessionBinding.CookieName(pending));
        Assert.Contains(LinkingSessionBinding.CookieName(pending), setCookie);
        Assert.Contains(_binding.CookieValue(pending), setCookie);
        Assert.Contains("httponly", setCookie, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("samesite=lax", setCookie, StringComparison.OrdinalIgnoreCase);
        // __Host- rules: Secure (even when the request looks like plain http behind API Gateway),
        // Path=/ and no Domain, so a sibling host cannot plant a cookie of its own.
        Assert.Contains("secure", setCookie, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("path=/", setCookie, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("domain=", setCookie, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void TheBindingKey_IsDerivedWithItsOwnLabel_NotTheRawSecret()
    {
        const string secret = "email-code-hmac-key";
        const string pending = "abc";
        using var raw = new System.Security.Cryptography.HMACSHA256(System.Text.Encoding.UTF8.GetBytes(secret));
        var naive = Convert.ToBase64String(raw.ComputeHash(System.Text.Encoding.UTF8.GetBytes($"cookie|{pending}")))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');

        var binding = new LinkingSessionBinding(secret);

        Assert.NotEqual(naive, binding.CookieValue(pending));
        Assert.Equal(binding.CookieValue(pending), new LinkingSessionBinding(secret).CookieValue(pending)); // stable across instances
        Assert.NotEqual(binding.CookieValue(pending), new LinkingSessionBinding(secret + "x").CookieValue(pending));
        Assert.NotEqual(binding.CookieValue(pending), binding.FormToken(pending)); // distinct purposes
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    public async Task WithoutAKey_TheBindingFailsClosed_AndTheLinkingPageRefuses(string? key)
    {
        var binding = new LinkingSessionBinding(key);
        var controller = new OAuthController(
            _mockUserAccounts.Object, _mockAuthorizationCodes.Object, _pendingAuthorizations, _mockAlexaTokens.Object,
            _mockGoogleIdentity.Object, AlexaClientId, AlexaClientSecret, GoogleClientId, ServerBaseUrl,
            binding, NullLogger<OAuthController>.Instance);
        controller.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        var result = await controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state");

        Assert.False(binding.IsConfigured);
        var content = Assert.IsType<ContentResult>(result);
        Assert.Equal(StatusCodes.Status503ServiceUnavailable, content.StatusCode);
        Assert.Equal(0, controller.ControllerContext.HttpContext.Response.Headers.SetCookie.Count);
        Assert.False(binding.FormTokenValid("p", binding.FormToken("p")));
        Assert.False(binding.IsBound(new DefaultHttpContext().Request, "p"));
    }

    [Fact]
    public async Task EveryStep_FromAnotherBrowser_IsRefused_AndTheSessionSurvives()
    {
        var pending = await PendingFromAuthorizeAsync();
        var other = ControllerWith([], EmailService(configured: true)); // a browser that never held the cookie

        foreach (var result in new[]
        {
            await other.EmailForm(pending),
            await other.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending)),
            await other.EmailVerify(pending, "a@example.com", "123456", csrf: _binding.FormToken(pending)),
            other.GoogleStart(pending),
            await other.GoogleCallback("google-code", pending, null),
            await other.GoogleCallback(null, pending, "access_denied"),
        })
        {
            AssertWrongBrowserRefusal(result);
        }
        Assert.NotNull(await _pendingAuthorizations.PeekAsync(pending)); // not burned by the stranger
        _mockAuthorizationCodes.Verify(a => a.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<TimeSpan?>()), Times.Never);
    }

    [Fact]
    public async Task ACookieForADifferentSession_DoesNotBindThisOne()
    {
        var mine = await PendingFromAuthorizeAsync();
        var victimBrowser = ControllerWith([], EmailService(configured: true));
        await victimBrowser.Authorize(AlexaClientId, AmazonRedirectUri, "victim-state");
        LinkingBrowser.HoldFromResponse(victimBrowser); // holds the victim's own session cookie only

        var result = await victimBrowser.EmailForm(mine);

        AssertWrongBrowserRefusal(result);
    }

    [Fact]
    public async Task EmailForms_RequireTheirAntiForgeryToken()
    {
        var (controller, pending) = await EmailFlowAsync();

        var noToken = await controller.EmailSend(pending, "a@example.com");
        var badToken = await controller.EmailVerify(pending, "a@example.com", "123456", csrf: "forged");

        AssertWrongBrowserRefusal(noToken);
        AssertWrongBrowserRefusal(badToken);
        Assert.Empty(_emailSender.Sent);
    }

    [Fact]
    public async Task EmailForm_RendersTheTokenInEveryForm()
    {
        var (controller, pending) = await EmailFlowAsync();

        var form = Assert.IsType<ContentResult>(await controller.EmailForm(pending)).Content!;
        var code = Assert.IsType<ContentResult>(await controller.EmailSend(pending, "a@example.com", csrf: _binding.FormToken(pending))).Content!;

        Assert.Contains($"name=\"csrf\" value=\"{_binding.FormToken(pending)}\"", form);
        Assert.Equal(2, System.Text.RegularExpressions.Regex.Matches(code, $"name=\"csrf\" value=\"{_binding.FormToken(pending)}\"").Count); // verify + resend forms
    }

    // ── Refusals render through the styled linking page (spec 030 review), never raw problem JSON ──

    private static string AssertRefusalPage(IActionResult result)
    {
        var content = Assert.IsType<ContentResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, content.StatusCode);
        Assert.StartsWith("text/html", content.ContentType);
        var html = content.Content!;
        Assert.Contains("<!doctype html>", html);
        Assert.Contains("class=\"eyebrow\"", html); // the same styled page as the chooser
        Assert.Contains("Alexa app", html);            // the way to start again
        Assert.DoesNotContain("<form", html);          // nothing here can finish a linking
        return html;
    }

    private static void AssertExpiredRefusal(IActionResult result) =>
        Assert.Contains("expired", AssertRefusalPage(result));

    private static void AssertWrongBrowserRefusal(IActionResult result) =>
        Assert.Contains("browser where", AssertRefusalPage(result));

    private async Task<string> PendingFromAuthorizeAsync()
    {
        var html = Assert.IsType<ContentResult>(await _controller.Authorize(AlexaClientId, AmazonRedirectUri, "amazon-state")).Content!;
        LinkingBrowser.HoldFromResponse(_controller);
        return System.Text.RegularExpressions.Regex.Match(html, "pending=([0-9a-f]{32})").Groups[1].Value;
    }

    private OAuthController ControllerWith(IEnumerable<IWebIdentityProvider> providers, EmailCodeService emails)
    {
        var controller = new OAuthController(
            _mockUserAccounts.Object, _mockAuthorizationCodes.Object, _pendingAuthorizations, _mockAlexaTokens.Object,
            _mockGoogleIdentity.Object, AlexaClientId, AlexaClientSecret, GoogleClientId, ServerBaseUrl,
            _binding, NullLogger<OAuthController>.Instance, providers, emails);
        controller.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };
        return controller;
    }

    private static EmailCodeService EmailService(bool configured) => new(
        new SqliteEmailCodeRepository(Path.Combine(Path.GetTempPath(), $"foodmgr-oauth-{Guid.NewGuid()}.db")),
        new CapturingSender(), new EmailCodeOptions { HmacKey = configured ? "k" : null }, TimeProvider.System,
        NullLogger<EmailCodeService>.Instance);

    private static string ExtractGoogleState(string? redirectUrl)
    {
        var uri = new Uri(redirectUrl!);
        var query = System.Web.HttpUtility.ParseQueryString(uri.Query);
        return query["state"]!;
    }
}
