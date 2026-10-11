using Google.Apis.Auth;
using Google.Apis.Auth.OAuth2;
using Google.Apis.Auth.OAuth2.Flows;
using Google.Apis.Auth.OAuth2.Responses;

namespace FoodManager.Api.Services;

/// <summary>Wraps Google.Apis.Auth for the two Google-facing operations this feature needs:
/// verifying an ID token (used both by the app's own calls and by /oauth/google-callback) and
/// exchanging an authorization code for tokens (used only by /oauth/google-callback). The
/// validator/exchanger delegates are injectable so tests don't need to reach real Google servers
/// (research.md §1/§2).</summary>
public class GoogleIdentityService : IGoogleIdentityService
{
    public delegate Task<GoogleJsonWebSignature.Payload> IdTokenValidator(string idToken);
    public delegate Task<TokenResponse> AuthorizationCodeExchanger(string code, string redirectUri);

    private readonly string _clientId;
    private readonly string _clientSecret;
    private readonly IdTokenValidator _validateIdToken;
    private readonly AuthorizationCodeExchanger _exchangeCode;

    public GoogleIdentityService(
        string clientId,
        string clientSecret,
        IdTokenValidator? validateIdToken = null,
        AuthorizationCodeExchanger? exchangeCode = null)
    {
        _clientId = clientId;
        _clientSecret = clientSecret;
        _validateIdToken = validateIdToken ?? DefaultValidateIdTokenAsync;
        _exchangeCode = exchangeCode ?? DefaultExchangeCodeAsync;
    }

    public async Task<(string Subject, string Email, string Name)> ValidateIdTokenAsync(string idToken)
    {
        var payload = await _validateIdToken(idToken);
        // An address Google has not verified is not proof of anything: it must never be stored as a
        // method's display address or shown to another user in the merge offer (spec 030). The identity
        // itself is the subject, so sign-in is unaffected.
        return (payload.Subject, payload.EmailVerified ? payload.Email : string.Empty, payload.Name);
    }

    public async Task<(string IdToken, string AccessToken, string? RefreshToken)> ExchangeAuthorizationCodeAsync(
        string code, string redirectUri)
    {
        var token = await _exchangeCode(code, redirectUri);
        return (token.IdToken, token.AccessToken, token.RefreshToken);
    }

    private Task<GoogleJsonWebSignature.Payload> DefaultValidateIdTokenAsync(string idToken) =>
        GoogleJsonWebSignature.ValidateAsync(idToken, new GoogleJsonWebSignature.ValidationSettings
        {
            Audience = new[] { _clientId }
        });

    private async Task<TokenResponse> DefaultExchangeCodeAsync(string code, string redirectUri)
    {
        using var flow = new GoogleAuthorizationCodeFlow(new GoogleAuthorizationCodeFlow.Initializer
        {
            ClientSecrets = new ClientSecrets { ClientId = _clientId, ClientSecret = _clientSecret }
        });
        return await flow.ExchangeCodeForTokenAsync("user", code, redirectUri, CancellationToken.None);
    }
}
