using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IUserAccountRepository
{
    /// <summary>Creates a new UserAccount on first sign-in for this Google subject, or returns
    /// the existing one — updating its Email/Name (not its GoogleSubject) if the caller's Google
    /// profile has changed since last time (spec 007, research.md §1).</summary>
    Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name);

    /// <summary>Resolves the account for a sign-in method <c>(provider, subject)</c>, creating the
    /// account and the method together if neither exists (spec 030). Race-safe: concurrent first
    /// calls for one method yield one account. For <c>google</c> an account that only has the legacy
    /// <c>GoogleSubject</c> (created before this feature) is found and gets its method row written.
    /// <paramref name="email"/>/<paramref name="name"/> are display-only, refreshed when supplied,
    /// and never used to match accounts (FR-011).</summary>
    Task<UserAccount> GetOrCreateBySignInAsync(string provider, string subject, string? email, string? name);

    Task<UserAccount?> GetByIdAsync(Guid id);

    /// <summary>The account that still holds this Google identity only as its legacy
    /// <c>GoogleSubject</c> (created before spec 030), or null. Method rows are looked up through
    /// <see cref="ISignInMethodRepository"/>; this is the read-through fallback for accounts the
    /// backfill has not reached yet.</summary>
    Task<UserAccount?> FindByLegacyGoogleSubjectAsync(string googleSubject);

    /// <summary>Sets the display address of the account (shown as "Signed in as"). Display only:
    /// never used to match accounts (spec 030, FR-011). No-op for an unknown account.</summary>
    Task SetEmailAsync(Guid userAccountId, string email);

    /// <summary>Forgets the legacy <c>GoogleSubject</c> (and its lookup) once the Google sign-in
    /// method is removed, so that Google identity no longer resolves to this account through the
    /// read-through fallback. No-op for an unknown account or one without a subject.</summary>
    Task ClearGoogleSubjectAsync(Guid userAccountId);

    /// <summary>Sets or overwrites which household this account's voice commands target
    /// (spec 007, FR-002/FR-009).</summary>
    Task SetDesignatedHouseholdAsync(Guid userAccountId, Guid householdId);

    /// <summary>Clears the designated household (unlinking a list as the Alexa voice list without
    /// disconnecting the Alexa OAuth link itself — that's <c>DELETE /users/me/alexa-link</c>).</summary>
    Task ClearDesignatedHouseholdAsync(Guid userAccountId);

    /// <summary>Permanently deletes the account record (spec 020, in-app account deletion) so its
    /// Google identity no longer resolves to it — the next sign-in starts a fresh account. Idempotent:
    /// no error if the account is already gone. Callers delete the account's tokens separately
    /// (<see cref="IAlexaOAuthTokenRepository.DeleteAllForAccountAsync"/>,
    /// <see cref="IAppSessionTokenRepository.DeleteAllForAccountAsync"/>).</summary>
    Task DeleteAsync(Guid userAccountId);
}
