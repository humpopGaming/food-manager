using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public enum AuthorizationCodeRedemptionOutcome
{
    Success,
    NotFound,
    AlreadyRedeemed,
    Expired
}

public record AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome Outcome, AuthorizationCode? Code);

public interface IAuthorizationCodeRepository
{
    /// <summary>Mints a single-use authorization code for <paramref name="userAccountId"/>, bound
    /// to <paramref name="redirectUri"/>. Valid for <paramref name="validFor"/> (default 5 minutes)
    /// from creation (research.md §3).</summary>
    Task<AuthorizationCode> GenerateAsync(
        Guid userAccountId, string redirectUri, TimeSpan? validFor = null, string? connectNonce = null);

    /// <summary>Atomically redeems <paramref name="code"/> if it is currently unredeemed and
    /// unexpired — mirrors <see cref="IInviteRepository"/>'s race-safety guarantee.</summary>
    Task<AuthorizationCodeRedemptionResult> RedeemAsync(string code);
}
