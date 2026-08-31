using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteConnectAttemptRepository : IConnectAttemptRepository
{
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromMinutes(15);

    /// <summary>How long after creation a bound-but-unconsumed attempt stays consumable — the
    /// 1-hour foreground resume window (FR-013, SC-003). F012-2: without this bound a bound attempt
    /// was consumable forever. CreatedAt is at most 15 min before the bind, so this is an
    /// ~45–60-minute post-bind window, well within the resume guarantee.</summary>
    private static readonly TimeSpan BoundResumeWindow = TimeSpan.FromHours(1);

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteConnectAttemptRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<ConnectAttempt> CreateAsync(
        string nonce,
        string codeChallenge,
        Guid? originatingListId,
        string? originatingListName,
        string originatingDeviceId,
        string? initiatingGoogleSubject,
        TimeSpan? validFor = null)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var attempt = new ConnectAttempt
        {
            Nonce = nonce,
            CodeChallenge = codeChallenge,
            OriginatingListId = originatingListId,
            OriginatingListName = originatingListName,
            OriginatingDeviceId = originatingDeviceId,
            InitiatingGoogleSubject = initiatingGoogleSubject,
            UserAccountId = null,
            CreatedAt = now,
            ExpiresAt = now + (validFor ?? DefaultValidFor),
            ConsumedAt = null
        };
        await _db.InsertAsync(attempt);
        return attempt;
    }

    public async Task<ConnectAttempt?> GetByNonceAsync(string nonce)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<ConnectAttempt>().Where(a => a.Nonce == nonce).FirstOrDefaultAsync();
    }

    public async Task<bool> TryBindUserAccountAsync(string nonce, Guid userAccountId)
    {
        await EnsureInitialisedAsync();
        var now = DateTimeOffset.UtcNow;
        var rowsAffected = await _db.ExecuteAsync(
            "UPDATE ConnectAttempt SET UserAccountId = ? WHERE Nonce = ? AND UserAccountId IS NULL AND ExpiresAt > ?",
            userAccountId, nonce, now);
        return rowsAffected == 1;
    }

    public async Task<ConnectAttemptConsumeResult> TryConsumeAsync(string nonce, string? originatingDeviceId = null)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        var boundCutoff = now - BoundResumeWindow;
        // The 15-minute ExpiresAt only governs the *unbound* window (FR-016), which the controller
        // enforces before calling this — re-applying it here broke the 1-h resume window (F2). But
        // a bound attempt must NOT be consumable forever (F012-2): bound the consume on
        // `CreatedAt > boundCutoff`. Also bind on the originating device when the caller supplies it
        // (F012-1 partial confused-deputy mitigation) — the poll caller passes
        // householdRepository.read().deviceId.
        var rowsAffected = await _db.ExecuteAsync(
            "UPDATE ConnectAttempt SET ConsumedAt = ? WHERE Nonce = ? AND ConsumedAt IS NULL AND UserAccountId IS NOT NULL "
            + "AND CreatedAt > ? AND (? IS NULL OR OriginatingDeviceId = ?)",
            now, nonce, boundCutoff, originatingDeviceId, originatingDeviceId);

        var current = await _db.Table<ConnectAttempt>().Where(a => a.Nonce == nonce).FirstOrDefaultAsync();

        if (rowsAffected == 1 && current is not null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, current);

        if (current is null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.NotFound, null);

        if (current.ConsumedAt is not null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.AlreadyConsumed, current);

        // Unbound-window expiry OR bound-resume-window expiry — both are terminal "expired" (FR-016 /
        // F012-2). A device-id mismatch also lands here (no bound attempt for this caller).
        if (current.ExpiresAt <= now || current.CreatedAt <= boundCutoff)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Expired, current);

        if (originatingDeviceId is not null && !string.Equals(current.OriginatingDeviceId, originatingDeviceId, StringComparison.Ordinal))
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Expired, current);

        return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.NotBound, current);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<ConnectAttempt>();
        _initialised = true;
    }
}
