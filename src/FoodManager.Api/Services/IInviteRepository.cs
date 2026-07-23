using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public enum InviteRedemptionOutcome
{
    Success,
    NotFound,
    AlreadyRedeemed,
    Expired
}

public record InviteRedemptionResult(InviteRedemptionOutcome Outcome, Invite? Invite);

public interface IInviteRepository
{
    /// <summary>Generates a single-use invite for <paramref name="householdId"/>, retrying the
    /// 5-digit code on collision against other currently-active invites. Valid for
    /// <paramref name="validFor"/> (default 1 hour) from creation. <paramref name="label"/> is the
    /// owner-assigned name for whoever redeems this specific code (spec 006, FR-029).</summary>
    Task<Invite> GenerateAsync(Guid householdId, string label, TimeSpan? validFor = null);

    /// <summary>Atomically redeems <paramref name="code"/> for <paramref name="deviceId"/> if it is
    /// currently unredeemed and unexpired — see research.md §3 for the race-safety guarantee.</summary>
    Task<InviteRedemptionResult> RedeemAsync(string code, string deviceId);
}
