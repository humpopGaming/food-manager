using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public enum ConnectAttemptConsumeOutcome
{
    /// <summary>This call consumed the attempt and is the one that mints the session token.</summary>
    Consumed,

    /// <summary>The attempt was already consumed by an earlier call — return the same result
    /// idempotently, without minting a second token.</summary>
    AlreadyConsumed,

    /// <summary>No attempt with this nonce.</summary>
    NotFound,

    /// <summary>Past <see cref="ConnectAttempt.ExpiresAt"/> and never consumed (FR-016).</summary>
    Expired,

    /// <summary>The attempt is live but <c>POST /oauth/token</c> has not bound a
    /// <see cref="ConnectAttempt.UserAccountId"/> yet — the caller should return <c>pending</c>.</summary>
    NotBound
}

public record ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome Outcome, ConnectAttempt? Attempt);

public interface IConnectAttemptRepository
{
    /// <summary>Persists a fresh attempt. Valid for <paramref name="validFor"/> (default
    /// 15 minutes, FR-016) from creation.</summary>
    Task<ConnectAttempt> CreateAsync(
        string nonce,
        string codeChallenge,
        Guid? originatingListId,
        string? originatingListName,
        string originatingDeviceId,
        string? initiatingGoogleSubject,
        TimeSpan? validFor = null);

    Task<ConnectAttempt?> GetByNonceAsync(string nonce);

    /// <summary>Atomically binds <paramref name="userAccountId"/> to the attempt, but only if it is
    /// still unexpired and not already bound. Returns false for an unknown, expired or
    /// already-bound attempt — an expired attempt must never later produce a connection
    /// (data-model.md §ConnectAttempt).</summary>
    Task<bool> TryBindUserAccountAsync(string nonce, Guid userAccountId);

    /// <summary>Atomically consumes the attempt (<c>ConsumedAt IS NULL AND ExpiresAt &gt; now AND
    /// UserAccountId IS NOT NULL</c>), mirroring <see cref="IAuthorizationCodeRepository"/>'s
    /// race-safety guarantee — exactly one concurrent caller gets
    /// <see cref="ConnectAttemptConsumeOutcome.Consumed"/>.</summary>
    Task<ConnectAttemptConsumeResult> TryConsumeAsync(string nonce, string? originatingDeviceId = null);
}
