using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;
using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>The verified identity a provider returned. <see cref="Subject"/> is the provider's
/// stable id for the person; email and name are display-only and may be absent.</summary>
public sealed record WebIdentity(string Subject, string? Email, string? Name);

/// <summary>A provider sign-in failed or returned something unusable. The message never contains
/// the provider's response body (it can echo secrets or personal data).</summary>
public sealed class WebIdentityException : Exception
{
    public WebIdentityException(string message, Exception? inner = null) : base(message, inner) { }
}

/// <summary>The per-sign-in secrets that bind a provider's authorization code to this server's
/// request (spec 030 review): a PKCE verifier (RFC 7636, S256) and an OIDC nonce. Generated when
/// the sign-in starts and kept server-side with the OAuth <c>state</c>; the provider only ever sees
/// the challenge, so an injected or stolen authorization code cannot be redeemed.</summary>
public sealed record ProviderFlow(string CodeVerifier, string Nonce)
{
    /// <summary><c>base64url(sha256(verifier))</c>.</summary>
    public string CodeChallenge =>
        Convert.ToBase64String(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.ASCII.GetBytes(CodeVerifier)))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');

    public static ProviderFlow Create() => new(RandomValue(), RandomValue());

    private static string RandomValue() =>
        Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
}

/// <summary>A server-side OAuth sign-in provider (Microsoft, Amazon), used by both the app's
/// browser-tab flow and the Alexa linking page (spec 030, research.md R6).</summary>
public interface IWebIdentityProvider
{
    /// <summary>The <see cref="FoodManager.Shared.Models.SignInProviders"/> constant.</summary>
    string Name { get; }

    /// <summary>False when the maintainer has not yet supplied this provider's client id and secret;
    /// the start endpoint then answers 503 and the app says the method isn't available.</summary>
    bool IsConfigured { get; }

    string BuildAuthorizeUrl(string state, string redirectUri, ProviderFlow flow);

    /// <summary>Exchanges the provider's authorization code and returns the verified identity. With a
    /// <paramref name="flow"/> the PKCE verifier is sent (and Microsoft's ID token nonce checked);
    /// <c>null</c> only for a sign-in that started before PKCE existed and is still in flight.</summary>
    Task<WebIdentity> ExchangeCodeAsync(string code, string redirectUri, ProviderFlow? flow, CancellationToken cancellationToken = default);
}

/// <summary>Microsoft personal accounts (the <c>consumers</c> tenant) via OpenID Connect: the
/// ID token is validated for signature (OIDC metadata keys), issuer, audience and lifetime, and the
/// subject is its <c>sub</c> claim (spec 030, FR-007/FR-011).</summary>
public sealed class MicrosoftIdentityProvider : IWebIdentityProvider
{
    // Personal Microsoft accounts all share this fixed tenant id in the `iss` claim.
    private const string ConsumersIssuer = "https://login.microsoftonline.com/9188040d-6c67-4c5b-b112-36a304b66dad/v2.0";
    private const string AuthorizeEndpoint = "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize";
    private const string TokenEndpoint = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token";
    private const string MetadataAddress = "https://login.microsoftonline.com/consumers/v2.0/.well-known/openid-configuration";

    private static readonly Lazy<ConfigurationManager<OpenIdConnectConfiguration>> DefaultMetadata = new(() =>
        new ConfigurationManager<OpenIdConnectConfiguration>(MetadataAddress, new OpenIdConnectConfigurationRetriever()));

    private readonly HttpClient _http;
    private readonly string? _clientId;
    private readonly string? _clientSecret;
    private readonly Func<CancellationToken, Task<IEnumerable<SecurityKey>>> _signingKeys;

    public MicrosoftIdentityProvider(
        HttpClient http, string? clientId, string? clientSecret,
        Func<CancellationToken, Task<IEnumerable<SecurityKey>>>? signingKeys = null)
    {
        _http = http;
        _clientId = clientId;
        _clientSecret = clientSecret;
        _signingKeys = signingKeys ?? (async ct => (await DefaultMetadata.Value.GetConfigurationAsync(ct)).SigningKeys);
    }

    public string Name => FoodManager.Shared.Models.SignInProviders.Microsoft;

    public bool IsConfigured => !string.IsNullOrWhiteSpace(_clientId) && !string.IsNullOrWhiteSpace(_clientSecret);

    public string BuildAuthorizeUrl(string state, string redirectUri, ProviderFlow flow) =>
        $"{AuthorizeEndpoint}?client_id={Uri.EscapeDataString(_clientId ?? string.Empty)}" +
        "&response_type=code" +
        $"&redirect_uri={Uri.EscapeDataString(redirectUri)}" +
        "&response_mode=query" +
        "&scope=openid%20email%20profile" +
        $"&state={Uri.EscapeDataString(state)}" +
        $"&nonce={Uri.EscapeDataString(flow.Nonce)}" +
        $"&code_challenge={Uri.EscapeDataString(flow.CodeChallenge)}" +
        "&code_challenge_method=S256";

    public async Task<WebIdentity> ExchangeCodeAsync(string code, string redirectUri, ProviderFlow? flow, CancellationToken cancellationToken = default)
    {
        if (!IsConfigured) throw new WebIdentityException("Microsoft sign-in is not configured.");

        string idToken;
        try
        {
            var form = new Dictionary<string, string>
            {
                ["client_id"] = _clientId!,
                ["client_secret"] = _clientSecret!,
                ["code"] = code,
                ["redirect_uri"] = redirectUri,
                ["grant_type"] = "authorization_code",
            };
            if (flow is not null) form["code_verifier"] = flow.CodeVerifier;
            using var response = await _http.PostAsync(TokenEndpoint, new FormUrlEncodedContent(form), cancellationToken);
            if (!response.IsSuccessStatusCode)
                throw new WebIdentityException($"Microsoft token endpoint answered {(int)response.StatusCode}.");
            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync(cancellationToken));
            idToken = doc.RootElement.TryGetProperty("id_token", out var t) ? t.GetString() ?? string.Empty : string.Empty;
        }
        catch (WebIdentityException)
        {
            throw;
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or TaskCanceledException)
        {
            throw new WebIdentityException("Microsoft token exchange failed.", ex);
        }
        if (string.IsNullOrEmpty(idToken)) throw new WebIdentityException("Microsoft returned no ID token.");

        var result = await new JsonWebTokenHandler().ValidateTokenAsync(idToken, new TokenValidationParameters
        {
            ValidIssuer = ConsumersIssuer,
            ValidAudience = _clientId,
            IssuerSigningKeys = await _signingKeys(cancellationToken),
            ValidateIssuer = true,
            ValidateAudience = true,
            ValidateLifetime = true,
            ValidateIssuerSigningKey = true,
            RequireSignedTokens = true,
            RequireExpirationTime = true,
            ClockSkew = TimeSpan.FromMinutes(2),
        });
        if (!result.IsValid || result.SecurityToken is not JsonWebToken jwt)
            throw new WebIdentityException("Microsoft ID token was not valid.");

        var subject = jwt.GetClaim("sub")?.Value;
        if (string.IsNullOrWhiteSpace(subject)) throw new WebIdentityException("Microsoft ID token has no subject.");

        // The nonce ties the ID token to the request this server started (replayed-token defence).
        if (flow is not null && (!jwt.TryGetClaim("nonce", out var nonce)
            || !System.Security.Cryptography.CryptographicOperations.FixedTimeEquals(
                System.Text.Encoding.UTF8.GetBytes(nonce.Value), System.Text.Encoding.UTF8.GetBytes(flow.Nonce))))
            throw new WebIdentityException("Microsoft ID token nonce did not match.");

        return new WebIdentity(subject, jwt.TryGetClaim("email", out var email) ? email.Value : null,
            jwt.TryGetClaim("name", out var name) ? name.Value : null);
    }
}
