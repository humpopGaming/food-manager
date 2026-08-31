using SQLite;

namespace FoodManager.Shared.Models;

/// <summary>What lets the app act as the signed-in <see cref="UserAccount"/> without
/// re-authenticating each launch (spec 012, FR-012, data-model.md §AppSessionToken). Stored as a
/// SHA-256 hash exactly like <see cref="AlexaOAuthToken"/>; the plaintext exists only on the
/// device. Deliberately has <em>no</em> <c>ExpiresAt</c> — invalidated only on sign-out, the
/// combined disconnect-and-sign-out, or a server-side account invalidation.</summary>
public class AppSessionToken
{
    [PrimaryKey]
    public Guid Id { get; set; }

    [Indexed]
    public Guid UserAccountId { get; set; }

    /// <summary>SHA-256 (hex) of the 256-bit opaque bearer token.</summary>
    [Indexed(Unique = true)]
    public string TokenHash { get; set; } = string.Empty;

    public DateTimeOffset CreatedAt { get; set; }

    /// <summary>Touched on use; supports "refreshed opportunistically" without a fixed expiry.</summary>
    public DateTimeOffset LastSeenAt { get; set; }

    /// <summary>Set on sign-out and on "Disconnect Alexa &amp; sign out" — for this device's token
    /// only. Plain "Disconnect Alexa" does NOT set this (FR-029).</summary>
    public DateTimeOffset? RevokedAt { get; set; }
}
