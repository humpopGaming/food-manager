using SQLite;

namespace FoodManager.Shared.Models;

public class AlexaOAuthToken
{
    [PrimaryKey]
    public Guid Id { get; set; }

    [Indexed]
    public Guid UserAccountId { get; set; }

    /// <summary>SHA-256 hash of the raw access token — never stored in plaintext, unlike the
    /// short-lived, low-value Invite.Code (spec 007 research.md §4).</summary>
    [Indexed(Unique = true)]
    public string AccessTokenHash { get; set; } = string.Empty;

    [Indexed(Unique = true)]
    public string RefreshTokenHash { get; set; } = string.Empty;

    public DateTimeOffset AccessTokenExpiresAt { get; set; }

    public DateTimeOffset CreatedAt { get; set; }

    /// <summary>Set on explicit disconnect (FR-008) or superseded by a new link for the same
    /// UserAccountId (FR-005 — "replaced, not duplicated").</summary>
    public DateTimeOffset? RevokedAt { get; set; }

    /// <summary>The Alexa user (<c>context.System.user.userId</c>) this link belongs to, once Alexa
    /// has used it or reported linking it. Alexa keeps one link per Alexa user, so a newer link for
    /// the same Alexa user supersedes this one.</summary>
    [Indexed]
    public string? AlexaUserId { get; set; }
}
