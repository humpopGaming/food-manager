namespace FoodManager.Api.Services;

public interface IAppSessionTokenRepository
{
    /// <summary>Mints a 256-bit opaque bearer token for <paramref name="userAccountId"/>, stores
    /// only its SHA-256 hash, and returns the plaintext (which exists only on the device from then
    /// on). Multiple live tokens per account are allowed — one per device.
    /// <para>When <paramref name="deviceId"/> is supplied, first revokes this account's other live
    /// tokens carrying that same <paramref name="deviceId"/>, so repeated polling from one device
    /// mints at most one new live token instead of accumulating orphaned ones (no token expires on
    /// its own — FR-012). Pass null to skip this (matches prior behavior).</para></summary>
    Task<string> IssueAsync(Guid userAccountId, string? deviceId = null);

    /// <summary>Resolves the account for a bearer token if its hash matches a row with
    /// <c>RevokedAt IS NULL</c>, touching <c>LastSeenAt</c>. Returns null for an unknown or
    /// revoked token. There is deliberately no expiry check (FR-012).</summary>
    Task<Guid?> ResolveAccountAsync(string rawToken);

    /// <summary>Revokes only the row for this exact token — other devices' tokens for the same
    /// account are untouched (data-model.md §AppSessionToken).</summary>
    Task RevokeAsync(string rawToken);

    /// <summary>Permanently deletes every session-token row for the account (spec 020, account
    /// deletion) — unlike <see cref="RevokeAsync"/>, which only marks one row revoked. Idempotent.</summary>
    Task DeleteAllForAccountAsync(Guid userAccountId);

    /// <summary>Re-points every session token of <paramref name="fromAccountId"/> to
    /// <paramref name="toAccountId"/> (account merge, spec 030): another device signed in as the
    /// merged-away account keeps working, now as the surviving one. Idempotent.</summary>
    Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId);
}
