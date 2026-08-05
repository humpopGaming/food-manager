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
    private readonly string _alexaClientId;
    private readonly string _alexaClientSecret;
    private readonly string _googleClientId;
    private readonly string _serverBaseUrl;

    public OAuthController(
        IUserAccountRepository userAccounts,
        IAuthorizationCodeRepository authorizationCodes,
        IAlexaOAuthTokenRepository alexaTokens,
        IGoogleIdentityService googleIdentity,
        string alexaClientId,
        string alexaClientSecret,
        string googleClientId,
        string serverBaseUrl)
    {
        _userAccounts = userAccounts;
        _authorizationCodes = authorizationCodes;
        _alexaTokens = alexaTokens;
        _googleIdentity = googleIdentity;
        _alexaClientId = alexaClientId;
        _alexaClientSecret = alexaClientSecret;
        _googleClientId = googleClientId;
        _serverBaseUrl = serverBaseUrl;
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

        var authorizationCode = await _authorizationCodes.GenerateAsync(account.Id, pending.RedirectUri);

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
        if (client_id != _alexaClientId || client_secret != _alexaClientSecret)
            return OAuthError("invalid_client");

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
        if (string.IsNullOrWhiteSpace(code))
            return OAuthError("invalid_grant");

        var result = await _authorizationCodes.RedeemAsync(code);
        if (result.Outcome != AuthorizationCodeRedemptionOutcome.Success || result.Code is null)
            return OAuthError("invalid_grant");

        if (result.Code.RedirectUri != redirectUri)
            return OAuthError("invalid_grant");

        var issued = await _alexaTokens.IssueAsync(result.Code.UserAccountId);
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
}
