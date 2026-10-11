using FoodManager.Shared.Models;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>Amazon-facing OAuth 2.0 Authorization Code Grant endpoints
/// (contracts/oauth-account-linking.md) — gated by the OAuth artifacts themselves (client
/// id/secret, authorization codes, tokens), not by `[Authorize]`/cookie auth. Federates
/// authentication to Google (research.md §1/§2) rather than building its own login screen.</summary>
[ApiController]
public class OAuthController : ControllerBase
{
    // Amazon's published account-linking redirect hosts (per its account-linking
    // documentation) — the only ones /oauth/authorize will ever redirect back to.
    private static readonly HashSet<string> AllowedAmazonRedirectHosts = new(StringComparer.OrdinalIgnoreCase)
    {
        "pitangui.amazon.com",
        "layla.amazon.com",
        "alexa.amazon.co.jp"
    };

    private readonly IUserAccountRepository _userAccounts;
    private readonly IAuthorizationCodeRepository _authorizationCodes;
    private readonly IPendingAuthorizationRepository _pendingAuthorizations;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly string _alexaClientId;
    private readonly string _alexaClientSecret;
    private readonly string _googleClientId;
    private readonly string _serverBaseUrl;
    private readonly ILogger<OAuthController> _logger;
    private readonly IReadOnlyList<IWebIdentityProvider> _webProviders;
    private readonly EmailCodeService? _emailCodes;
    private readonly AlexaLinkCompletion _linkCompletion;
    private readonly LinkingSessionBinding _binding;

    public OAuthController(
        IUserAccountRepository userAccounts,
        IAuthorizationCodeRepository authorizationCodes,
        IPendingAuthorizationRepository pendingAuthorizations,
        IAlexaOAuthTokenRepository alexaTokens,
        IGoogleIdentityService googleIdentity,
        string alexaClientId,
        string alexaClientSecret,
        string googleClientId,
        string serverBaseUrl,
        LinkingSessionBinding binding,
        ILogger<OAuthController> logger,
        IEnumerable<IWebIdentityProvider>? webProviders = null,
        EmailCodeService? emailCodes = null)
    {
        _webProviders = (webProviders ?? []).ToList();
        _emailCodes = emailCodes;
        _linkCompletion = new AlexaLinkCompletion(authorizationCodes);
        _binding = binding;
        _userAccounts = userAccounts;
        _authorizationCodes = authorizationCodes;
        _pendingAuthorizations = pendingAuthorizations;
        _alexaTokens = alexaTokens;
        _googleIdentity = googleIdentity;
        _alexaClientId = alexaClientId;
        _alexaClientSecret = alexaClientSecret;
        _googleClientId = googleClientId;
        _serverBaseUrl = serverBaseUrl;
        _logger = logger;
    }

    [HttpGet("/oauth/authorize")]
    public async Task<IActionResult> Authorize(
        [FromQuery] string? client_id,
        [FromQuery] string? redirect_uri,
        [FromQuery] string? state,
        [FromQuery] string? response_type = "code")
    {
        if (client_id != _alexaClientId)
            return Problem(title: "Unknown client_id.", statusCode: StatusCodes.Status400BadRequest);

        if (redirect_uri is null
            || !Uri.TryCreate(redirect_uri, UriKind.Absolute, out var parsedRedirectUri)
            || !AllowedAmazonRedirectHosts.Contains(parsedRedirectUri.Host))
        {
            return Problem(title: "Unrecognized redirect_uri.", statusCode: StatusCodes.Status400BadRequest);
        }

        // No server key for the browser binding (deployed without EmailCode:HmacKey): refuse rather
        // than run an unbound linking session.
        if (!_binding.IsConfigured)
        {
            _logger.LogError("Alexa linking refused: the linking-session binding key (EmailCode:HmacKey) is not configured.");
            return Refusal("Linking is temporarily unavailable. Please try again later.", StatusCodes.Status503ServiceUnavailable);
        }

        var correlationId = Guid.NewGuid().ToString("N");
        await _pendingAuthorizations.SaveAsync(correlationId, redirect_uri, state);
        // Bind the session to this browser: every later step checks the cookie before it can finish.
        _binding.Issue(HttpContext, correlationId);

        return LinkingHtml(LinkingPage.Chooser(ChooserOptions(correlationId)));
    }

    /// <summary>The sign-in methods the linking page offers, in the order the app's own sign-in uses
    /// (Amazon first: it is the account the Alexa app is already signed in to). A method that is not
    /// configured on this server is hidden rather than shown and failing.</summary>
    private List<LinkingOption> ChooserOptions(string pending)
    {
        var options = new List<LinkingOption>();
        var p = Uri.EscapeDataString(pending);
        if (_webProviders.Any(w => w.Name == SignInProviders.Amazon && w.IsConfigured))
            options.Add(new LinkingOption("amazon", "Continue with Amazon", $"/auth/web/amazon/start?purpose=alexa&pending={p}"));
        if (!string.IsNullOrWhiteSpace(_googleClientId))
            options.Add(new LinkingOption("google", "Continue with Google", $"/oauth/google-start?pending={p}"));
        if (_webProviders.Any(w => w.Name == SignInProviders.Microsoft && w.IsConfigured))
            options.Add(new LinkingOption("microsoft", "Continue with Microsoft", $"/auth/web/microsoft/start?purpose=alexa&pending={p}"));
        if (_emailCodes is { IsConfigured: true })
            options.Add(new LinkingOption("email", "Continue with email", $"/oauth/email?pending={p}"));
        return options;
    }

    /// <summary>Server-rendered HTML for the Alexa app's in-app browser: never cached, never framed,
    /// no scripts, and no referrer (the pending id travels in the URL).</summary>
    private ContentResult LinkingHtml(string html)
    {
        if (ControllerContext.HttpContext is { } http)
        {
            http.Response.Headers.CacheControl = "no-store";
            http.Response.Headers["Content-Security-Policy"] =
                "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'";
            http.Response.Headers["Referrer-Policy"] = "no-referrer";
            http.Response.Headers["X-Content-Type-Options"] = "nosniff";
        }
        return new ContentResult { Content = html, ContentType = "text/html; charset=utf-8", StatusCode = StatusCodes.Status200OK };
    }

    // ── The linking page's email option: a two-step server-rendered form ─────────

    [HttpGet("/oauth/email")]
    public async Task<IActionResult> EmailForm([FromQuery] string? pending)
    {
        if (!await PendingIsAliveAsync(pending))
            return ExpiredSession();
        if (!_binding.IsBound(Request, pending))
            return WrongBrowser();
        return LinkingHtml(LinkingPage.EmailAddress(pending!, _binding.FormToken(pending!)));
    }

    /// <summary>The linking session was started in another browser (or the cookie is gone): refuse
    /// before anything can finish, without consuming the session.</summary>
    private ContentResult WrongBrowser() => Refusal(
        "This sign-in has to be finished in the browser where it was started.");

    private ContentResult ExpiredSession() => Refusal(
        "This sign-in has expired or was already used.");

    /// <summary>A refusal a person in a browser sees: the styled page (not raw problem JSON) with a
    /// way to start again, and the same 400 status as before.</summary>
    private ContentResult Refusal(string message, int status = StatusCodes.Status400BadRequest)
    {
        var page = LinkingHtml(LinkingPage.Refusal(message));
        page.StatusCode = status;
        return page;
    }

    [HttpPost("/oauth/email/send")]
    public async Task<IActionResult> EmailSend(
        [FromForm] string? pending, [FromForm] string? email, [FromForm] string? resend = null, [FromForm] string? csrf = null)
    {
        var isResend = !string.IsNullOrEmpty(resend);
        if (!await PendingIsAliveAsync(pending))
            return ExpiredSession();
        if (!_binding.IsBound(Request, pending) || !_binding.FormTokenValid(pending, csrf))
            return WrongBrowser();
        var token = _binding.FormToken(pending!);
        if (_emailCodes is null)
            return LinkingHtml(LinkingPage.EmailAddress(pending!, token, "Email sign-in isn't available right now."));

        StartResult result;
        try
        {
            // The pending id doubles as the request id, so a double tap sends one email, not two.
            // A deliberate "Resend code" has no request id: it is a new request, subject to the
            // 60 second cooldown.
            result = await _emailCodes.StartAsync(email ?? string.Empty, isResend ? null : pending, RequestClientIp.From(HttpContext));
        }
        catch (Exception ex)
        {
            _logger.LogError("Linking page email start failed to send ({ErrorType}).", ex.GetType().Name);
            return LinkingHtml(isResend
                ? LinkingPage.EmailCode(pending!, (email ?? string.Empty).Trim(), token, "We couldn't send the email. Try again.")
                : LinkingPage.EmailAddress(pending!, token, "We couldn't send the email. Check the address and try again."));
        }

        return result.Outcome switch
        {
            StartOutcome.Sent or StartOutcome.AlreadySent => LinkingHtml(LinkingPage.EmailCode(pending!, (email ?? string.Empty).Trim(), token)),
            StartOutcome.InvalidAddress => LinkingHtml(LinkingPage.EmailAddress(pending!, token, "That doesn't look like an email address.")),
            StartOutcome.RateLimited => LinkingHtml(isResend
                ? LinkingPage.EmailCode(pending!, (email ?? string.Empty).Trim(), token,
                    $"Too many codes requested. Try again in {WaitText(result.RetryAfterSeconds)}.")
                : LinkingPage.EmailAddress(pending!, token, $"Too many codes requested. Try again in {WaitText(result.RetryAfterSeconds)}.")),
            _ => LinkingHtml(LinkingPage.EmailAddress(pending!, token, "Email sign-in isn't available right now.")),
        };
    }

    [HttpPost("/oauth/email/verify")]
    public async Task<IActionResult> EmailVerify(
        [FromForm] string? pending, [FromForm] string? email, [FromForm] string? code, [FromForm] string? csrf = null)
    {
        if (!await PendingIsAliveAsync(pending))
            return ExpiredSession();
        if (!_binding.IsBound(Request, pending) || !_binding.FormTokenValid(pending, csrf))
            return WrongBrowser();
        var token = _binding.FormToken(pending!);
        if (_emailCodes is null)
            return LinkingHtml(LinkingPage.EmailAddress(pending!, token, "Email sign-in isn't available right now."));

        var address = (email ?? string.Empty).Trim();
        var verified = await _emailCodes.VerifyAsync(address, code, RequestClientIp.From(HttpContext));
        switch (verified.Outcome)
        {
            case VerifyOutcome.Success:
                break;
            case VerifyOutcome.Mismatch:
                var left = verified.AttemptsLeft;
                return LinkingHtml(LinkingPage.EmailCode(pending!, address, token, left <= 0
                    ? "That code isn't right."
                    : $"That code isn't right. {left} {(left == 1 ? "try" : "tries")} left."));
            case VerifyOutcome.Expired:
                return LinkingHtml(LinkingPage.EmailAddress(pending!, token, "That code has expired. Send a new one."));
            case VerifyOutcome.RateLimited:
                return LinkingHtml(LinkingPage.EmailCode(pending!, address, token, verified.Daily
                    ? "Too many tries. Try again tomorrow, or use another sign-in method."
                    : $"Too many tries. Try again in {WaitText(verified.RetryAfterSeconds)}."));
            default:
                return LinkingHtml(LinkingPage.EmailAddress(pending!, token, "Email sign-in isn't available right now."));
        }

        var consumed = await _pendingAuthorizations.ConsumeAsync(pending!);
        if (consumed is null)
            return ExpiredSession();

        var normalised = SignInMethod.NormaliseEmail(address);
        var account = await _userAccounts.GetOrCreateBySignInAsync(
            SignInProviders.Email, SignInMethod.SubjectForEmail(normalised), normalised, null);
        return Redirect(await _linkCompletion.SuccessRedirectAsync(account.Id, consumed));
    }

    private async Task<bool> PendingIsAliveAsync(string? pending) =>
        !string.IsNullOrWhiteSpace(pending) && await _pendingAuthorizations.PeekAsync(pending) is not null;

    private static string WaitText(int seconds) =>
        seconds >= 120 ? $"{(int)Math.Ceiling(seconds / 60.0)} minutes" : $"{seconds} {(seconds == 1 ? "second" : "seconds")}";

    /// <summary>The Google option of the linking page: unchanged behaviour (redirect to Google, then
    /// <see cref="GoogleCallback"/>), now reached from the chooser instead of directly.</summary>
    [HttpGet("/oauth/google-start")]
    public IActionResult GoogleStart([FromQuery] string? pending)
    {
        if (string.IsNullOrWhiteSpace(pending))
            return ExpiredSession();
        if (!_binding.IsBound(Request, pending))
            return WrongBrowser();

        var googleRedirectUri = $"{_serverBaseUrl}/oauth/google-callback";
        var googleAuthorizeUrl =
            "https://accounts.google.com/o/oauth2/v2/auth" +
            $"?client_id={Uri.EscapeDataString(_googleClientId)}" +
            $"&redirect_uri={Uri.EscapeDataString(googleRedirectUri)}" +
            "&response_type=code" +
            "&scope=openid%20email%20profile" +
            $"&state={Uri.EscapeDataString(pending)}";

        return Redirect(googleAuthorizeUrl);
    }

    [HttpGet("/oauth/google-callback")]
    public async Task<IActionResult> GoogleCallback(
        [FromQuery] string? code,
        [FromQuery] string? state,
        [FromQuery] string? error)
    {
        // Check the browser before consuming: a callback from another browser must not burn the session.
        if (state is null || await _pendingAuthorizations.PeekAsync(state) is null)
            return ExpiredSession();
        if (!_binding.IsBound(Request, state))
            return WrongBrowser();
        var pending = await _pendingAuthorizations.ConsumeAsync(state);
        if (pending is null)
            return ExpiredSession();

        if (error is not null)
        {
            return Redirect(AlexaLinkCompletion.DeniedRedirect(pending));
        }

        if (string.IsNullOrWhiteSpace(code))
            return Problem(title: "Missing code.", statusCode: StatusCodes.Status400BadRequest);

        var googleRedirectUri = $"{_serverBaseUrl}/oauth/google-callback";
        var (idToken, _, _) = await _googleIdentity.ExchangeAuthorizationCodeAsync(code, googleRedirectUri);
        var (subject, email, name) = await _googleIdentity.ValidateIdTokenAsync(idToken);
        var account = await _userAccounts.GetOrCreateByGoogleSubjectAsync(subject, email, name);

        return Redirect(await _linkCompletion.SuccessRedirectAsync(account.Id, pending));
    }

    [HttpPost("/oauth/token")]
    public async Task<IActionResult> Token(
        [FromForm] string? grant_type,
        [FromForm] string? code,
        [FromForm] string? redirect_uri,
        [FromForm] string? client_id,
        [FromForm] string? client_secret,
        [FromForm] string? refresh_token)
    {
        // RFC 6749 §2.3.1: HTTP Basic auth is the preferred way for a client to authenticate
        // to the token endpoint, and Amazon's Alexa account-linking token calls use it exclusively
        // rather than form-encoded client_id/client_secret — so those form fields are always empty
        // for this caller and Basic auth must be checked too.
        if (TryGetBasicAuthCredentials(out var basicClientId, out var basicClientSecret))
        {
            client_id = basicClientId;
            client_secret = basicClientSecret;
        }

        if (client_id != _alexaClientId || client_secret != _alexaClientSecret)
        {
            var authHeader = Request.Headers.Authorization.ToString();
            var authScheme = string.IsNullOrEmpty(authHeader) ? "(none)" : authHeader.Split(' ')[0];
            _logger.LogWarning(
                "OAuth token: invalid_client. client_id match={ClientIdMatch}, client_secret match={ClientSecretMatch}, " +
                "received secret={ReceivedSecretMask}, expected secret={ExpectedSecretMask}, Authorization header scheme={AuthScheme}",
                client_id == _alexaClientId, client_secret == _alexaClientSecret,
                MaskSecret(client_secret), MaskSecret(_alexaClientSecret), authScheme);
            return OAuthError("invalid_client");
        }

        switch (grant_type)
        {
            case "authorization_code":
                return await HandleAuthorizationCodeGrantAsync(code, redirect_uri);
            case "refresh_token":
                return await HandleRefreshTokenGrantAsync(refresh_token);
            default:
                return OAuthError("unsupported_grant_type");
        }
    }

    private async Task<IActionResult> HandleAuthorizationCodeGrantAsync(string? code, string? redirectUri)
    {
        var stopwatch = System.Diagnostics.Stopwatch.StartNew();

        if (string.IsNullOrWhiteSpace(code))
        {
            _logger.LogWarning("OAuth token: invalid_grant, missing code. Elapsed={ElapsedMs}ms", stopwatch.ElapsedMilliseconds);
            return OAuthError("invalid_grant");
        }

        var result = await _authorizationCodes.RedeemAsync(code);
        if (result.Outcome != AuthorizationCodeRedemptionOutcome.Success || result.Code is null)
        {
            _logger.LogWarning(
                "OAuth token: invalid_grant, redeem outcome={Outcome}. Elapsed={ElapsedMs}ms",
                result.Outcome, stopwatch.ElapsedMilliseconds);
            return OAuthError("invalid_grant");
        }

        if (result.Code.RedirectUri != redirectUri)
        {
            _logger.LogWarning(
                "OAuth token: invalid_grant, redirect_uri mismatch. Stored={StoredRedirectUri}, Received={ReceivedRedirectUri}. Elapsed={ElapsedMs}ms",
                result.Code.RedirectUri, redirectUri, stopwatch.ElapsedMilliseconds);
            return OAuthError("invalid_grant");
        }

        var issued = await _alexaTokens.IssueAsync(result.Code.UserAccountId);

        _logger.LogInformation("OAuth token: issued successfully. Elapsed={ElapsedMs}ms", stopwatch.ElapsedMilliseconds);
        return Ok(new
        {
            access_token = issued.AccessToken,
            refresh_token = issued.RefreshToken,
            token_type = "Bearer",
            expires_in = 3600
        });
    }

    private async Task<IActionResult> HandleRefreshTokenGrantAsync(string? refreshToken)
    {
        if (string.IsNullOrWhiteSpace(refreshToken))
            return OAuthError("invalid_grant");

        var rotated = await _alexaTokens.RotateAccessTokenAsync(refreshToken);
        if (rotated is null)
            return OAuthError("invalid_grant");

        return Ok(new
        {
            access_token = rotated.Value.AccessToken,
            token_type = "Bearer",
            expires_in = 3600
        });
    }

    private ObjectResult OAuthError(string error) => new(new { error }) { StatusCode = StatusCodes.Status400BadRequest };

    private bool TryGetBasicAuthCredentials(out string? clientId, out string? clientSecret)
    {
        clientId = null;
        clientSecret = null;

        var authHeader = Request.Headers.Authorization.ToString();
        if (!authHeader.StartsWith("Basic ", StringComparison.OrdinalIgnoreCase))
            return false;

        try
        {
            var decoded = Convert.FromBase64String(authHeader["Basic ".Length..]);
            var credentials = System.Text.Encoding.UTF8.GetString(decoded);
            var separatorIndex = credentials.IndexOf(':');
            if (separatorIndex < 0) return false;

            clientId = Uri.UnescapeDataString(credentials[..separatorIndex]);
            clientSecret = Uri.UnescapeDataString(credentials[(separatorIndex + 1)..]);
            return true;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    // Diagnostic-only: never logs the full secret, just enough to spot the mismatch class
    // (whitespace, truncation, wrong value entirely) without leaking the credential.
    private static string MaskSecret(string? secret)
    {
        if (secret is null) return "(null)";
        if (secret.Length == 0) return "(empty, len=0)";
        if (secret.Length <= 4) return $"(len={secret.Length}, too short to mask)";
        return $"{secret[..2]}...{secret[^2..]} (len={secret.Length})";
    }
}
