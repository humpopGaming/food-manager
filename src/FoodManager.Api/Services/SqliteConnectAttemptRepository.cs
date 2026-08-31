using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

public class SqliteConnectAttemptRepository : IConnectAttemptRepository
{
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromMinutes(15);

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

    public async Task<ConnectAttemptConsumeResult> TryConsumeAsync(string nonce)
    {
        await EnsureInitialisedAsync();

        var now = DateTimeOffset.UtcNow;
        // No `ExpiresAt > now` predicate here: once an attempt is bound (UserAccountId set) the
        // server-side link is fully established, and the user has the full 1-hour resume window to
        // pick it up (FR-013, SC-003) — the 15-minute ExpiresAt only governs the *unbound* window
        // (FR-016), which the controller already enforces before calling this. Re-applying expiry
        // here made a link that bound seconds in become un-consumable 15 min later (F2).
        var rowsAffected = await _db.ExecuteAsync(
            "UPDATE ConnectAttempt SET ConsumedAt = ? WHERE Nonce = ? AND ConsumedAt IS NULL AND UserAccountId IS NOT NULL",
            now, nonce);

        var current = await _db.Table<ConnectAttempt>().Where(a => a.Nonce == nonce).FirstOrDefaultAsync();

        if (rowsAffected == 1 && current is not null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, current);

        if (current is null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.NotFound, null);

        if (current.ConsumedAt is not null)
            return new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.AlreadyConsumed, current);

        if (current.ExpiresAt <= now)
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
