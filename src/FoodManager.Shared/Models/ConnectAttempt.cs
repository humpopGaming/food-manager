using SQLite;

namespace FoodManager.Shared.Models;

/// <summary>The one-time value the app mints at the start of every Alexa connect attempt
/// (spec 012, data-model.md §ConnectAttempt). Carries enough context to finish the job when the
/// flow returns via the App Link redirect — or when it doesn't return at all and the app has to
/// poll <c>GET /link-status</c>. Consumed exactly once, via the same atomic conditional
/// <c>UPDATE</c> as <see cref="AuthorizationCode"/>.</summary>
public class ConnectAttempt
{
    /// <summary>256-bit random, base64url. Sent as the OAuth <c>state</c>. Never reused.</summary>
    [PrimaryKey]
    public string Nonce { get; set; } = string.Empty;

    /// <summary><c>S256(code_verifier)</c>; the verifier itself never leaves the device until the
    /// exchange (research.md §4).</summary>
    public string CodeChallenge { get; set; } = string.Empty;

    /// <summary>The list the flow was launched from; null when launched from Settings
    /// (FR-009 → prompt for a list).</summary>
    public Guid? OriginatingListId { get; set; }

    /// <summary>The originating list's display name, captured at attempt creation so a local-only
    /// list can be promoted to a server-authoritative <see cref="Household"/> on designation
    /// (FR-026) without a second round trip. Null when there is no originating list.</summary>
    public string? OriginatingListName { get; set; }

    /// <summary>The app's local <c>deviceId</c>, needed to apply the owner-only designation rule
    /// (FR-010) without a second round trip.</summary>
    public string OriginatingDeviceId { get; set; } = string.Empty;

    /// <summary>The identity the app was signed in as when the attempt started, or null if
    /// anonymous. Compared against the completing identity to detect a mismatch (FR-033).</summary>
    public string? InitiatingGoogleSubject { get; set; }

    /// <summary>Null until the flow completes; set when <c>POST /oauth/token</c> resolves the
    /// account for this nonce.</summary>
    public Guid? UserAccountId { get; set; }

    public DateTimeOffset CreatedAt { get; set; }

    /// <summary><see cref="CreatedAt"/> + 15 minutes (FR-016).</summary>
    public DateTimeOffset ExpiresAt { get; set; }

    /// <summary>Set when <c>/link-status</c> first returns a completed result <em>and</em> mints a
    /// session token.</summary>
    public DateTimeOffset? ConsumedAt { get; set; }
}
