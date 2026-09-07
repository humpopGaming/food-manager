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

    /// <summary>Redeems <paramref name="code"/> for <paramref name="deviceId"/> AND creates the
    /// resulting <see cref="Membership"/> row as one atomic operation (spec 013 data-model.md
    /// "Transactional Operations") — replaces the caller's previous two-call sequence
    /// (<see cref="RedeemAsync"/> then <c>IMembershipRepository.CreateAsync</c>), which had no
    /// shared transaction and could leave a consumed invite with no membership on a crash between
    /// the two calls. On <see cref="InviteRedemptionOutcome.Success"/>, the membership has already
    /// been created — callers must NOT also call <c>IMembershipRepository.CreateAsync</c>.</summary>
    Task<InviteRedemptionResult> RedeemAndCreateMembershipAsync(string code, string deviceId);
}
