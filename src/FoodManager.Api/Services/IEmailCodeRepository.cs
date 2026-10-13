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

    /// <summary>When this code was first issued. A resend moves <see cref="SentAt"/> and
    /// <see cref="ExpiresAt"/> but never this, so the service can cap how long repeated resends keep
    /// one code alive. Unset (default) on codes issued before this existed.</summary>
    public DateTimeOffset IssuedAt { get; set; }

    /// <summary>Random per-code value the code is derived from (with the server key and the
    /// address), so a resend while the code is still live can send the <em>same</em> code again
    /// without the code itself ever being stored. Empty on codes issued before this existed.</summary>
    public string Salt { get; set; } = string.Empty;
}

/// <summary>Implemented only by the local (SQLite) store: wipes every code and rate counter, for the
/// Development-only reset the device suite calls between runs. The DynamoDB store does not
/// implement it, so there is no way to bulk-delete production data through it.</summary>
public interface IResettableEmailCodeStore
{
    Task ResetAsync();
}

/// <summary>Storage for email codes and the rate counters that protect sending (spec 030, R7).
/// Counter and attempt updates are atomic in the store, never read-then-write.</summary>
public interface IEmailCodeRepository
{
    Task<EmailCodeState?> GetAsync(string emailHash);

    /// <summary>Stores a freshly sent code, replacing any prior state for the address (attempts reset, unused).</summary>
    Task SaveAsync(EmailCodeState state);

    /// <summary>Atomically takes one attempt slot <em>before</em> the guess is compared, so a burst of
    /// parallel guesses can never exceed <paramref name="maxAttempts"/>. Returns the number of
    /// attempts used including this one, or null when there is no live code or the limit is
    /// already reached (conditional update under the maximum).</summary>
    Task<int?> TryTakeAttemptAsync(string emailHash, int maxAttempts);

    /// <summary>Records a resend of the still-live code: the request id, send time and expiry change
    /// (attempts are never reset, so a resend gives no extra guesses). False when there is no unused code.</summary>
    Task<bool> MarkResentAsync(string emailHash, string requestId, DateTimeOffset sentAt, DateTimeOffset expiresAt);

    /// <summary>Atomically marks the code used. True only for the one call that did it; false when
    /// there is no code or it was already used.</summary>
    Task<bool> MarkUsedAsync(string emailHash);

    Task DeleteAsync(string emailHash);

    /// <summary>Atomically increments the counter for <paramref name="key"/> in the
    /// <paramref name="window"/>-sized bucket containing <paramref name="now"/> and returns the new
    /// count, or null, <em>without incrementing</em>, when the counter is already at
    /// <paramref name="limit"/>: a refused request never uses up quota. Buckets expire on their own.</summary>
    Task<int?> TryIncrementRateAsync(string key, DateTimeOffset now, TimeSpan window, int limit);

    /// <summary>Gives back one count taken by <see cref="TryIncrementRateAsync"/> (never below zero),
    /// for when a later check refused the same request.</summary>
    Task ReleaseRateAsync(string key, DateTimeOffset now, TimeSpan window);
}
