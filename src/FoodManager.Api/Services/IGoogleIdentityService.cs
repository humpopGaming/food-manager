namespace FoodManager.Api.Services;

/// <summary>Seam so controllers depend on an interface (matching this project's existing
/// repository-interface convention) rather than the concrete <see cref="GoogleIdentityService"/>
/// directly — lets controller tests mock Google verification without real network calls.</summary>
public interface IGoogleIdentityService
{
    Task<(string Subject, string Email, string Name)> ValidateIdTokenAsync(string idToken);

    Task<(string IdToken, string AccessToken, string? RefreshToken)> ExchangeAuthorizationCodeAsync(
        string code, string redirectUri);
}
