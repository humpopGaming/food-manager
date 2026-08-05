using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IUserAccountRepository
{
    /// <summary>Creates a new UserAccount on first sign-in for this Google subject, or returns
    /// the existing one — updating its Email/Name (not its GoogleSubject) if the caller's Google
    /// profile has changed since last time (spec 007, research.md §1).</summary>
    Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name);

    Task<UserAccount?> GetByIdAsync(Guid id);

    /// <summary>Sets or overwrites which household this account's voice commands target
    /// (spec 007, FR-002/FR-009).</summary>
    Task SetDesignatedHouseholdAsync(Guid userAccountId, Guid householdId);

    /// <summary>Clears the designated household (unlinking a list as the Alexa voice list without
    /// disconnecting the Alexa OAuth link itself — that's <c>DELETE /users/me/alexa-link</c>).</summary>
    Task ClearDesignatedHouseholdAsync(Guid userAccountId);
}
