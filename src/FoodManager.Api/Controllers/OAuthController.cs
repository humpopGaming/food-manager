using System.Collections.Concurrent;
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

    // Correlates the in-flight Amazon -> Google -> Amazon redirect chain (a handful of minutes
    // at most, per real user). Deliberately in-memory, not a SQLite table: this is transient
    // hand-off data with no value once the flow completes or is abandoned, unlike AuthorizationCode
    // itself (which callers redeem later, from a different request).
    private static readonly ConcurrentDictionary<string, (string RedirectUri, string? State)> PendingAuthorizations = new();

    private readonly IUserAccountRepository _userAccounts;
    private readonly IAuthorizationCodeRepository _authorizationCodes;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly IConnectAttemptRepository? _connectAttempts;
    private readonly string _alexaClientId;
    private readonly string _alexaClientSecret;
    private readonly string _googleClientId;
    private readonly string _serverBaseUrl;
    private readonly ILogger<OAuthController> _logger;

    public OAuthController(
        IUserAccountRepository userAccounts,
        IAuthorizationCodeRepository authorizationCodes,
        IAlexaOAuthTokenRepository alexaTokens,
        IGoogleIdentityService googleIdentity,
        string alexaClientId,
        string alexaClientSecret,
        string googleClientId,
        string serverBaseUrl,
        ILogger<OAuthController> logger,
        IConnectAttemptRepository? connectAttempts = null)
    {
        _userAccounts = userAccounts;
        _authorizationCodes = authorizationCodes;
        _alexaTokens = alexaTokens;
        _googleIdentity = googleIdentity;
        _connectAttempts = connectAttempts;
        _alexaClientId = alexaClientId;
        _alexaClientSecret = alexaClientSecret;
        _googleClientId = googleClientId;
        _serverBaseUrl = serverBaseUrl;
        _logger = logger;
    }

    [HttpGet("/oauth/authorize")]
    public IActionResult Authorize(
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

        var correlationId = Guid.NewGuid().ToString("N");
        PendingAuthorizations[correlationId] = (redirect_uri, state);

        var googleRedirectUri = $"{_serverBaseUrl}/oauth/google-callback";
        var googleAuthorizeUrl =
            "https://accounts.google.com/o/oauth2/v2/auth" +
            $"?client_id={Uri.EscapeDataString(_googleClientId)}" +
            $"&redirect_uri={Uri.EscapeDataString(googleRedirectUri)}" +
            "&response_type=code" +
            "&scope=openid%20email%20profile" +
            $"&state={correlationId}";

        return Redirect(googleAuthorizeUrl);
    }

    [HttpGet("/oauth/google-callback")]
    public async Task<IActionResult> GoogleCallback(
        [FromQuery] string? code,
        [FromQuery] string? state,
        [FromQuery] string? error)
    {
        if (state is null || !PendingAuthorizations.TryRemove(state, out var pending))
            return Problem(title: "Unknown or expired linking session.", statusCode: StatusCodes.Status400BadRequest);

        if (error is not null)
        {
            var amazonState = Uri.EscapeDataString(pending.State ?? string.Empty);
            return Redirect($"{pending.RedirectUri}?error=access_denied&state={amazonState}");
        }

        if (string.IsNullOrWhiteSpace(code))
            return Problem(title: "Missing code.", statusCode: StatusCodes.Status400BadRequest);

        var googleRedirectUri = $"{_serverBaseUrl}/oauth/google-callback";
        var (idToken, _, _) = await _googleIdentity.ExchangeAuthorizationCodeAsync(code, googleRedirectUri);
        var (subject, email, name) = await _googleIdentity.ValidateIdTokenAsync(idToken);
        var account = await _userAccounts.GetOrCreateByGoogleSubjectAsync(subject, email, name);

        // pending.State carries the Alexa Connect Experience app nonce through Amazon's own round
        // trip (spec 012, contracts/app-to-app-linking.md); recorded on the code so token
        // redemption can bind the ConnectAttempt. Harmless for a plain spec 007 link — there is
        // simply no ConnectAttempt row matching Amazon's own random state.
        var authorizationCode = await _authorizationCodes.GenerateAsync(
            account.Id, pending.RedirectUri, connectNonce: pending.State);

        var escapedAmazonState = Uri.EscapeDataString(pending.State ?? string.Empty);
        return Redirect($"{pending.RedirectUri}?code={authorizationCode.Code}&state={escapedAmazonState}");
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

        // Bind the Alexa Connect Experience attempt (spec 012) so the app's resume-poll succeeds
        // even though the device never saw the redirect. Atomic, and only for an unexpired,
        // unconsumed attempt — an expired attempt must never later produce a connection
        // (data-model.md §ConnectAttempt). A failure here never fails the token issue.
        if (_connectAttempts is not null && !string.IsNullOrEmpty(result.Code.ConnectNonce))
        {
            var bound = await _connectAttempts.TryBindUserAccountAsync(result.Code.ConnectNonce, result.Code.UserAccountId);
            if (!bound)
                _logger.LogInformation("OAuth token: connect attempt {Nonce} not bound (unknown/expired/already bound).", result.Code.ConnectNonce);
        }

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
