using SQLite;

namespace FoodManager.Shared.Models;

public class AuthorizationCode
{
    [PrimaryKey]
    public string Code { get; set; } = string.Empty;

    public Guid UserAccountId { get; set; }

    /// <summary>Amazon's `redirect_uri` at the time this code was minted; re-validated against
    /// the token-exchange request's `redirect_uri` per OAuth 2.0 §4.1.3 (spec 007).</summary>
    public string RedirectUri { get; set; } = string.Empty;

    public DateTimeOffset CreatedAt { get; set; }

    public DateTimeOffset ExpiresAt { get; set; }

    public DateTimeOffset? RedeemedAt { get; set; }
}
