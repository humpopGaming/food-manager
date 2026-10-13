using System.Collections.Concurrent;

namespace FoodManager.Api.Services;

/// <summary>Process-memory <see cref="IPendingAuthorizationRepository"/> for the "Local" storage
/// backend (single-process dev / test). The DynamoDB implementation is the one that matters in
/// production — see <see cref="IPendingAuthorizationRepository"/> for why shared storage is
/// mandatory once the API runs on more than one instance.</summary>
public class InMemoryPendingAuthorizationRepository : IPendingAuthorizationRepository
{
    private static readonly TimeSpan DefaultTtl = TimeSpan.FromMinutes(10);

    private readonly ConcurrentDictionary<string, (string RedirectUri, string? State, DateTimeOffset ExpiresAt)> _pending = new();

    public Task SaveAsync(string correlationId, string redirectUri, string? state, TimeSpan? ttl = null)
    {
        _pending[correlationId] = (redirectUri, state, DateTimeOffset.UtcNow + (ttl ?? DefaultTtl));
        return Task.CompletedTask;
    }

    public Task<PendingAuthorization?> PeekAsync(string correlationId)
    {
        if (!_pending.TryGetValue(correlationId, out var entry) || entry.ExpiresAt <= DateTimeOffset.UtcNow)
            return Task.FromResult<PendingAuthorization?>(null);

        return Task.FromResult<PendingAuthorization?>(
            new PendingAuthorization(correlationId, entry.RedirectUri, entry.State));
    }

    public Task<PendingAuthorization?> ConsumeAsync(string correlationId)
    {
        if (!_pending.TryRemove(correlationId, out var entry) || entry.ExpiresAt <= DateTimeOffset.UtcNow)
            return Task.FromResult<PendingAuthorization?>(null);

        return Task.FromResult<PendingAuthorization?>(
            new PendingAuthorization(correlationId, entry.RedirectUri, entry.State));
    }
}
