namespace FoodManager.Api.Services;

/// <summary>The last step of Alexa account linking, shared by every sign-in method on the linking
/// page: once an account is proven, mint the single-use authorization code Amazon will redeem at
/// <c>/oauth/token</c> and send the browser back to Amazon with the original <c>state</c>. Existing
/// Alexa tokens are untouched, so users who already linked never have to link again.</summary>
public sealed class AlexaLinkCompletion
{
    private readonly IAuthorizationCodeRepository _authorizationCodes;

    public AlexaLinkCompletion(IAuthorizationCodeRepository authorizationCodes)
    {
        _authorizationCodes = authorizationCodes;
    }

    /// <summary>The URL to redirect to Amazon with, carrying a fresh authorization code for the account.</summary>
    public async Task<string> SuccessRedirectAsync(Guid userAccountId, PendingAuthorization pending)
    {
        var authorizationCode = await _authorizationCodes.GenerateAsync(userAccountId, pending.RedirectUri);
        var escapedState = Uri.EscapeDataString(pending.State ?? string.Empty);
        return $"{pending.RedirectUri}?code={authorizationCode.Code}&state={escapedState}";
    }

    /// <summary>The URL to redirect to Amazon with when the user declined or the sign-in failed.</summary>
    public static string DeniedRedirect(PendingAuthorization pending) =>
        $"{pending.RedirectUri}?error=access_denied&state={Uri.EscapeDataString(pending.State ?? string.Empty)}";
}
