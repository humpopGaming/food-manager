using System.Security.Cryptography;
using System.Text;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class HandoffRequest
{
    public string? Handoff { get; set; }
    public string? CodeVerifier { get; set; }
    public string? DeviceId { get; set; }
}

/// <summary>Browser-based sign-in with Microsoft and Amazon (spec 030, contracts/auth-api.md). The
/// server runs the whole OAuth flow so one integration per provider serves both the app (this
/// controller, <c>purpose=app</c>) and the Alexa linking page (<c>purpose=alexa</c>). For the app,
/// the finished sign-in is carried back as a one-time <em>handoff</em> that only the starting app
/// can redeem: it is bound to a PKCE challenge, so another app that registers the same custom URL
/// scheme gets nothing usable.</summary>
[ApiController]
public class WebAuthController : ControllerBase
{
    /// <summary>The custom scheme the app registers (AndroidManifest) to receive the handoff.</summary>
    public const string AppCallbackScheme = "com.humpopgaming.foodmanager.auth";

    private readonly IReadOnlyDictionary<string, IWebIdentityProvider> _providers;
    private readonly IWebAuthRepository _web;
    private readonly SignInService _signIn;
    private readonly IUserAccountRepository _userAccounts;
    private readonly IPendingAuthorizationRepository _pendingAuthorizations;
    private readonly AlexaLinkCompletion _linkCompletion;
    private readonly LinkingSessionBinding _binding;
    private readonly string _serverBaseUrl;
    private readonly ILogger<WebAuthController> _logger;

    public WebAuthController(
        IEnumerable<IWebIdentityProvider> providers,
        IWebAuthRepository web,
        SignInService signIn,
        IUserAccountRepository userAccounts,
        IPendingAuthorizationRepository pendingAuthorizations,
        AlexaLinkCompletion linkCompletion,
        LinkingSessionBinding binding,
        IConfiguration configuration,
        ILogger<WebAuthController> logger)
    {
        _providers = providers.ToDictionary(p => p.Name, StringComparer.OrdinalIgnoreCase);
        _web = web;
        _signIn = signIn;
        _userAccounts = userAccounts;
        _pendingAuthorizations = pendingAuthorizations;
        _linkCompletion = linkCompletion;
        _binding = binding;
        _serverBaseUrl = (configuration["Server:BaseUrl"] ?? "https://localhost:5001").TrimEnd('/');
        _logger = logger;
    }

    [HttpGet("/auth/web/{provider}/start")]
    public async Task<IActionResult> Start(
        string provider,
        [FromQuery] string? purpose,
        [FromQuery] string? codeChallenge,
        [FromQuery] string? pending = null)
    {
        if (!_providers.TryGetValue(provider, out var identityProvider))
            return NotFound();
        if (!identityProvider.IsConfigured)
            return StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "provider_unavailable" });

        WebAuthState webState;
        switch (purpose)
        {
            case "app":
                if (string.IsNullOrWhiteSpace(codeChallenge) || codeChallenge.Length is < 43 or > 128)
                    return Problem(title: "codeChallenge is required.", statusCode: StatusCodes.Status400BadRequest);
                webState = new WebAuthState("app", codeChallenge, null);
                break;
            case "alexa":
                // From the Alexa linking page: the pending authorization must still be alive.
                if (string.IsNullOrWhiteSpace(pending) || await _pendingAuthorizations.PeekAsync(pending) is null)
                    return Problem(title: "Unknown or expired linking session.", statusCode: StatusCodes.Status400BadRequest);
                if (!_binding.IsBound(Request, pending))
                    return WrongBrowser();
                webState = new WebAuthState("alexa", null, pending);
                break;
            default:
                return Problem(title: "Unsupported purpose.", statusCode: StatusCodes.Status400BadRequest);
        }

        // PKCE + nonce for the provider round trip: the provider gets the challenge, the server keeps
        // the verifier with the state, so a stolen or injected authorization code is useless.
        var flow = ProviderFlow.Create();
        var state = await _web.SaveStateAsync(webState with { ProviderCodeVerifier = flow.CodeVerifier, ProviderNonce = flow.Nonce });
        return Redirect(identityProvider.BuildAuthorizeUrl(state, CallbackUri(identityProvider.Name), flow));
    }

    [HttpGet("/auth/web/{provider}/callback")]
    public async Task<IActionResult> Callback(
        string provider,
        [FromQuery] string? code,
        [FromQuery] string? state,
        [FromQuery] string? error)
    {
        if (!_providers.TryGetValue(provider, out var identityProvider))
            return NotFound();

        var stored = string.IsNullOrEmpty(state) ? null : await _web.ConsumeStateAsync(state);
        if (stored is null)
            return Problem(title: "Unknown or expired sign-in session.", statusCode: StatusCodes.Status400BadRequest);

        if (stored.Purpose == "alexa")
            return await AlexaCallbackAsync(identityProvider, stored, code, error);

        if (stored.Purpose != "app")
            return Problem(title: "Unsupported purpose.", statusCode: StatusCodes.Status400BadRequest);

        if (!string.IsNullOrEmpty(error) || string.IsNullOrWhiteSpace(code))
            return AppRedirect("error", "cancelled"); // the user closed or declined the provider's page

        WebIdentity identity;
        try
        {
            identity = await identityProvider.ExchangeCodeAsync(code, CallbackUri(identityProvider.Name), FlowOf(stored), HttpContext.RequestAborted);
        }
        catch (WebIdentityException ex)
        {
            _logger.LogWarning("Web sign-in ({Provider}): code exchange failed ({ErrorType}).", identityProvider.Name, ex.GetType().Name);
            return AppRedirect("error", "failed");
        }

        var handoff = await _web.SaveHandoffAsync(new WebAuthHandoff(
            identityProvider.Name, identity.Subject, identity.Email, identity.Name, stored.CodeChallenge ?? string.Empty));
        return AppRedirect("handoff", handoff);
    }

    /// <summary>The Alexa linking page's Microsoft/Amazon option: prove the account, then finish
    /// exactly as the Google callback does (authorization code, back to Amazon with the original
    /// state). A declined or failed sign-in sends Amazon <c>access_denied</c>, as Google does.</summary>
    private async Task<IActionResult> AlexaCallbackAsync(IWebIdentityProvider identityProvider, WebAuthState stored, string? code, string? error)
    {
        // Check the browser before consuming: a callback from another browser must not burn the session.
        if (string.IsNullOrEmpty(stored.AlexaCorrelationId) || await _pendingAuthorizations.PeekAsync(stored.AlexaCorrelationId) is null)
            return Problem(title: "Unknown or expired linking session.", statusCode: StatusCodes.Status400BadRequest);
        if (!_binding.IsBound(Request, stored.AlexaCorrelationId))
            return WrongBrowser();
        var pending = await _pendingAuthorizations.ConsumeAsync(stored.AlexaCorrelationId);
        if (pending is null)
            return Problem(title: "Unknown or expired linking session.", statusCode: StatusCodes.Status400BadRequest);

        if (!string.IsNullOrEmpty(error) || string.IsNullOrWhiteSpace(code))
            return Redirect(AlexaLinkCompletion.DeniedRedirect(pending));

        WebIdentity identity;
        try
        {
            identity = await identityProvider.ExchangeCodeAsync(code, CallbackUri(identityProvider.Name), FlowOf(stored), HttpContext.RequestAborted);
        }
        catch (WebIdentityException ex)
        {
            _logger.LogWarning("Alexa linking ({Provider}): code exchange failed ({ErrorType}).", identityProvider.Name, ex.GetType().Name);
            return Redirect(AlexaLinkCompletion.DeniedRedirect(pending));
        }

        var account = await _userAccounts.GetOrCreateBySignInAsync(identityProvider.Name, identity.Subject, identity.Email, identity.Name);
        return Redirect(await _linkCompletion.SuccessRedirectAsync(account.Id, pending));
    }

    /// <summary>Redeems the handoff from the browser sign-in. Single use, 2 minutes, and only with
    /// the PKCE verifier whose S256 matches the challenge it was bound to.</summary>
    [HttpPost("/auth/handoff")]
    public async Task<IActionResult> Handoff([FromBody] HandoffRequest request)
    {
        var handoff = string.IsNullOrWhiteSpace(request.Handoff) ? null : await _web.ConsumeHandoffAsync(request.Handoff);
        if (handoff is null || string.IsNullOrWhiteSpace(request.CodeVerifier) || !VerifierMatches(request.CodeVerifier, handoff.CodeChallenge))
            return BadRequest(new { error = "handoff_invalid" });

        return Ok(await _signIn.SignInAsync(handoff.Provider, handoff.Subject, handoff.Email, handoff.Name, request.DeviceId));
    }

    /// <summary>PKCE S256: <c>base64url(sha256(verifier)) == challenge</c>, compared in constant time.</summary>
    internal static bool VerifierMatches(string verifier, string challenge)
    {
        var computed = Convert.ToBase64String(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        return CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(computed), Encoding.ASCII.GetBytes(challenge));
    }

    private static ProviderFlow? FlowOf(WebAuthState stored) =>
        stored.ProviderCodeVerifier is { Length: > 0 } verifier && stored.ProviderNonce is { Length: > 0 } nonce
            ? new ProviderFlow(verifier, nonce)
            : null; // a sign-in that started before PKCE existed and is still in flight

    private ObjectResult WrongBrowser() => Problem(
        title: "This sign-in has to be finished in the browser where it was started. Go back to the Alexa app and try again.",
        statusCode: StatusCodes.Status400BadRequest);

    private string CallbackUri(string providerName) => $"{_serverBaseUrl}/auth/web/{providerName}/callback";

    private static RedirectResult AppRedirect(string key, string value) =>
        new($"{AppCallbackScheme}://callback?{key}={Uri.EscapeDataString(value)}");
}
