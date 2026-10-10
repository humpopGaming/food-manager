using SQLite;

namespace FoodManager.Api.Services;

/// <summary>One live email sign-in code per address (spec 030, data-model.md §EmailCode). The code
/// itself is never stored, only an HMAC of it; the address is never stored, only its hash.</summary>
public class EmailCodeState
{
    /// <summary>sha256 hex of the normalised address.</summary>
    [PrimaryKey]
    public string EmailHash { get; set; } = string.Empty;

    /// <summary>HMAC-SHA256(secret, <c>normalisedEmail|code</c>).</summary>
    public string CodeHmac { get; set; } = string.Empty;

    /// <summary>The client request id of the last send; the same id inside the expiry window sends nothing.</summary>
    public string RequestId { get; set; } = string.Empty;

    public DateTimeOffset ExpiresAt { get; set; }

    /// <summary>Wrong guesses so far; at the limit the code is dead.</summary>
    public int Attempts { get; set; }

    /// <summary>True after a successful verify: a code is single use.</summary>
    public bool Used { get; set; }

    /// <summary>For the resend cooldown.</summary>
    public DateTimeOffset SentAt { get; set; }
}

/// <summary>Storage for email codes and the rate counters that protect sending (spec 030, R7).
/// Counter and attempt updates are atomic in the store, never read-then-write.</summary>
public interface IEmailCodeRepository
{
    Task<EmailCodeState?> GetAsync(string emailHash);

    /// <summary>Stores a freshly sent code, replacing any prior state for the address (attempts reset, unused).</summary>
    Task SaveAsync(EmailCodeState state);

    /// <summary>Atomically adds one wrong attempt and returns the new count (0 when there is no code).</summary>
    Task<int> IncrementAttemptsAsync(string emailHash);

    /// <summary>Atomically marks the code used. True only for the one call that did it; false when
    /// there is no code or it was already used.</summary>
    Task<bool> MarkUsedAsync(string emailHash);

    Task DeleteAsync(string emailHash);

    /// <summary>Atomically increments the counter for <paramref name="key"/> in the
    /// <paramref name="window"/>-sized bucket containing <paramref name="now"/> and returns the new count.
    /// Buckets expire on their own.</summary>
    Task<int> IncrementRateAsync(string key, DateTimeOffset now, TimeSpan window);
}
