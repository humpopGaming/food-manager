using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IAlexaOAuthTokenRepository
{
    /// <summary>Issues a new access/refresh token pair for the given account, revoking any
    /// existing active pair for that account first (spec 007, FR-005 — "replaced, not
    /// duplicated"). Returns the raw (unhashed) token values — the only time they're ever
    /// available in plaintext, since only their hashes are persisted (research.md §4).</summary>
    Task<(string AccessToken, string RefreshToken, DateTimeOffset AccessTokenExpiresAt)> IssueAsync(Guid userAccountId);

    /// <summary>Looks up a raw access token by hash, excluding revoked or expired rows.</summary>
    Task<AlexaOAuthToken?> FindByAccessTokenAsync(string rawAccessToken);

    /// <summary>Rotates the access token in place for the row matching the given raw refresh
    /// token — same row, new access-token hash/expiry, refresh-token hash unchanged. Returns null
    /// if the refresh token is unknown or revoked.</summary>
    Task<(string AccessToken, DateTimeOffset AccessTokenExpiresAt)?> RotateAccessTokenAsync(string rawRefreshToken);

    /// <summary>Revokes every non-revoked token row for the given account (FR-008 disconnect).
    /// Idempotent — no error if nothing was linked.</summary>
    Task RevokeAllForAccountAsync(Guid userAccountId);

    /// <summary>Whether the given account currently has a non-revoked token row — i.e. the Alexa
    /// link exists. Deliberately NOT gated on <c>AccessTokenExpiresAt</c>: Amazon refreshes the
    /// access token lazily (only when the user speaks to the skill), so a valid link's row is
    /// routinely expired. Backs GET /users/me's `alexaLinked` and the by-identity poll.</summary>
    Task<bool> HasActiveTokenAsync(Guid userAccountId);

    /// <summary>Whether the given account has ever had a token row, revoked or not. Read together
    /// with <see cref="HasActiveTokenAsync"/>: a revoked link with no active one means Alexa most
    /// likely still shows the skill as enabled and linked (revoking here cannot unlink it on
    /// Amazon's side), so reconnecting means disabling and re-enabling the skill there, not just
    /// enabling it.</summary>
    Task<bool> WasEverLinkedAsync(Guid userAccountId);

    /// <summary>Ties the given token row to the Alexa user it was linked by, and revokes any other
    /// live link held for that Alexa user: Alexa keeps one link per user, so linking the skill under
    /// another account ends the old account's link on Amazon's side. Idempotent.</summary>
    Task BindAlexaUserAsync(Guid tokenId, Guid userAccountId, string alexaUserId);

    /// <summary>Revokes the link held for the given Alexa user (the skill was disabled in the Alexa
    /// app). No error when there is none.</summary>
    Task RevokeForAlexaUserAsync(string alexaUserId);

    /// <summary>Permanently deletes every token row for the account, revoked or not (spec 020,
    /// account deletion) — <see cref="RevokeAllForAccountAsync"/> only marks them revoked and keeps
    /// the hashes. Idempotent.</summary>
    Task DeleteAllForAccountAsync(Guid userAccountId);

    /// <summary>Re-points every Alexa token row of <paramref name="fromAccountId"/> to
    /// <paramref name="toAccountId"/> (account merge, spec 030) so an existing Alexa link follows the
    /// surviving account without re-linking. The caller decides whether to move or delete when the
    /// target already has a link. Idempotent.</summary>
    Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId);
}
