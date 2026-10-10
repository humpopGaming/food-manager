using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IMembershipRepository
{
    Task<Membership> CreateAsync(Guid householdId, string deviceId, string label);
    Task<bool> ExistsAsync(Guid householdId, string deviceId);

    /// <summary>All members of <paramref name="householdId"/> — powers the members drawer
    /// (spec 006, FR-025); callers must independently verify the requester is the owner.</summary>
    Task<IReadOnlyList<Membership>> GetAllForHouseholdAsync(Guid householdId);

    /// <summary>Removes one member's row. Idempotent — no error if <paramref name="deviceId"/>
    /// was already not a member (spec 006, FR-026/FR-028/FR-033/FR-034).</summary>
    Task DeleteAsync(Guid householdId, string deviceId);

    /// <summary>Moves a member's row from <paramref name="oldKey"/> to <paramref name="newKey"/> within
    /// one household, keeping its label and join time (an account's voice-list membership key changes
    /// when its Google subject is removed or the account is merged — spec 030, research.md R11/R12).
    /// Idempotent: if <paramref name="oldKey"/> is absent nothing happens, and if
    /// <paramref name="newKey"/> already exists the old row is simply removed.</summary>
    Task RekeyAsync(Guid householdId, string oldKey, string newKey);
}
