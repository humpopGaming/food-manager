using System.Net.Http.Headers;
using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Login with Amazon, server side (spec 030): authorization-code flow with the
/// <c>profile</c> scope, then <c>GET https://api.amazon.com/user/profile</c>; the subject is the
/// profile's <c>user_id</c>. The Alexa linking page and the app use this one security profile, so
/// they ask Amazon for the same <c>user_id</c> through one code path (research.md R6/R8).</summary>
public sealed class AmazonIdentityProvider : IWebIdentityProvider
{
    private const string AuthorizeEndpoint = "https://www.amazon.com/ap/oa";
    private const string TokenEndpoint = "https://api.amazon.com/auth/o2/token";
    private const string ProfileEndpoint = "https://api.amazon.com/user/profile";

    private readonly HttpClient _http;
    private readonly string? _clientId;
    private readonly string? _clientSecret;

    public AmazonIdentityProvider(HttpClient http, string? clientId, string? clientSecret)
    {
        _http = http;
        _clientId = clientId;
        _clientSecret = clientSecret;
    }

    public string Name => FoodManager.Shared.Models.SignInProviders.Amazon;

    public bool IsConfigured => !string.IsNullOrWhiteSpace(_clientId) && !string.IsNullOrWhiteSpace(_clientSecret);

    public string BuildAuthorizeUrl(string state, string redirectUri, ProviderFlow flow) =>
        $"{AuthorizeEndpoint}?client_id={Uri.EscapeDataString(_clientId ?? string.Empty)}" +
        "&scope=profile" +
        "&response_type=code" +
        $"&redirect_uri={Uri.EscapeDataString(redirectUri)}" +
        $"&state={Uri.EscapeDataString(state)}" +
        $"&code_challenge={Uri.EscapeDataString(flow.CodeChallenge)}" +
        "&code_challenge_method=S256";

    public async Task<WebIdentity> ExchangeCodeAsync(string code, string redirectUri, ProviderFlow? flow, CancellationToken cancellationToken = default)
    {
        if (!IsConfigured) throw new WebIdentityException("Amazon sign-in is not configured.");

        try
        {
            string accessToken;
            var form = new Dictionary<string, string>
            {
                ["grant_type"] = "authorization_code",
                ["code"] = code,
                ["redirect_uri"] = redirectUri,
                ["client_id"] = _clientId!,
                ["client_secret"] = _clientSecret!,
            };
            if (flow is not null) form["code_verifier"] = flow.CodeVerifier;
            using (var tokenResponse = await _http.PostAsync(TokenEndpoint, new FormUrlEncodedContent(form), cancellationToken))
            {
                if (!tokenResponse.IsSuccessStatusCode)
                    throw new WebIdentityException($"Amazon token endpoint answered {(int)tokenResponse.StatusCode}.");
                using var doc = JsonDocument.Parse(await tokenResponse.Content.ReadAsStringAsync(cancellationToken));
                accessToken = doc.RootElement.TryGetProperty("access_token", out var t) ? t.GetString() ?? string.Empty : string.Empty;
            }
            if (string.IsNullOrEmpty(accessToken)) throw new WebIdentityException("Amazon returned no access token.");

            using var profileRequest = new HttpRequestMessage(HttpMethod.Get, ProfileEndpoint);
            profileRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
            using var profileResponse = await _http.SendAsync(profileRequest, cancellationToken);
            if (!profileResponse.IsSuccessStatusCode)
                throw new WebIdentityException($"Amazon profile endpoint answered {(int)profileResponse.StatusCode}.");

            using var profile = JsonDocument.Parse(await profileResponse.Content.ReadAsStringAsync(cancellationToken));
            var userId = Read(profile.RootElement, "user_id");
            if (string.IsNullOrWhiteSpace(userId)) throw new WebIdentityException("Amazon profile has no user_id.");
            return new WebIdentity(userId, Read(profile.RootElement, "email"), Read(profile.RootElement, "name"));
        }
        catch (WebIdentityException)
        {
            throw;
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or TaskCanceledException)
        {
            throw new WebIdentityException("Amazon sign-in failed.", ex);
        }
    }

    private static string? Read(JsonElement root, string name) =>
        root.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;
}
