namespace FoodManager.Api.Services;

/// <summary>The transient hand-off data for one in-flight Amazon -> Google -> Amazon account-linking
/// redirect chain, keyed by a server-generated correlation id.</summary>
public record PendingAuthorization(string CorrelationId, string RedirectUri, string? State);

/// <summary>Stores <see cref="PendingAuthorization"/> across the two requests that make up the
/// account-linking redirect chain (<c>/oauth/authorize</c> then <c>/oauth/google-callback</c>).
///
/// This MUST be shared storage, not process memory: on AWS Lambda the two requests are minutes
/// apart (a Google sign-in happens in between) and routinely land on different execution
/// environments, so an in-process dictionary loses the session and the callback 400s with
/// "Unknown or expired linking session".</summary>
public interface IPendingAuthorizationRepository
{
    /// <summary>Stashes the hand-off for <paramref name="correlationId"/>, valid for
    /// <paramref name="ttl"/> (default 10 minutes) from now.</summary>
    Task SaveAsync(string correlationId, string redirectUri, string? state, TimeSpan? ttl = null);

    /// <summary>Atomically fetches and removes the pending authorization for
    /// <paramref name="correlationId"/>. Returns <c>null</c> if it is unknown, already consumed,
    /// or expired — the caller treats all three the same way.</summary>
    Task<PendingAuthorization?> ConsumeAsync(string correlationId);

    /// <summary>Reads the pending authorization without removing it (the Alexa linking page's
    /// multi-step email form needs to confirm the session is still alive between steps). Null if
    /// unknown, consumed or expired.</summary>
    Task<PendingAuthorization?> PeekAsync(string correlationId);
}
