namespace FoodManager.Api.Services;

public interface IAppSessionTokenRepository
{
    /// <summary>Mints a 256-bit opaque bearer token for <paramref name="userAccountId"/>, stores
    /// only its SHA-256 hash, and returns the plaintext (which exists only on the device from then
    /// on). Multiple live tokens per account are allowed — one per device.</summary>
    Task<string> IssueAsync(Guid userAccountId);

    /// <summary>Resolves the account for a bearer token if its hash matches a row with
    /// <c>RevokedAt IS NULL</c>, touching <c>LastSeenAt</c>. Returns null for an unknown or
    /// revoked token. There is deliberately no expiry check (FR-012).</summary>
    Task<Guid?> ResolveAccountAsync(string rawToken);

    /// <summary>Revokes only the row for this exact token — other devices' tokens for the same
    /// account are untouched (data-model.md §AppSessionToken).</summary>
    Task RevokeAsync(string rawToken);
}
