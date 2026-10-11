using SQLite;

namespace FoodManager.Api.Services;

public class SqliteEmailCodeRepository : IEmailCodeRepository, IResettableEmailCodeStore
{
    private class RateCounterRow
    {
        [PrimaryKey]
        public string Key { get; set; } = string.Empty;
        public int Count { get; set; }
        public DateTimeOffset ExpiresAt { get; set; }
    }

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteEmailCodeRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<EmailCodeState?> GetAsync(string emailHash)
    {
        await EnsureInitialisedAsync();
        return await _db.Table<EmailCodeState>().Where(c => c.EmailHash == emailHash).FirstOrDefaultAsync();
    }

    public async Task SaveAsync(EmailCodeState state)
    {
        await EnsureInitialisedAsync();
        state.Attempts = 0;
        state.Used = false;
        await _db.InsertOrReplaceAsync(state);
    }

    public async Task<int?> TryTakeAttemptAsync(string emailHash, int maxAttempts)
    {
        await EnsureInitialisedAsync();
        int? taken = null;
        await _db.RunInTransactionAsync(conn =>
        {
            // The limit is part of the UPDATE's WHERE, so the check and the increment are one step.
            var changed = conn.Execute(
                "UPDATE EmailCodeState SET Attempts = Attempts + 1 WHERE EmailHash = ? AND Used = 0 AND Attempts < ?",
                emailHash, maxAttempts);
            if (changed > 0)
                taken = conn.ExecuteScalar<int>("SELECT Attempts FROM EmailCodeState WHERE EmailHash = ?", emailHash);
        });
        return taken;
    }

    public async Task<bool> MarkResentAsync(string emailHash, string requestId, DateTimeOffset sentAt)
    {
        await EnsureInitialisedAsync();
        var changed = await _db.ExecuteAsync(
            "UPDATE EmailCodeState SET RequestId = ?, SentAt = ? WHERE EmailHash = ? AND Used = 0",
            requestId, sentAt.UtcTicks, emailHash);
        return changed > 0;
    }

    public async Task<bool> MarkUsedAsync(string emailHash)
    {
        await EnsureInitialisedAsync();
        var won = false;
        // Check and set under one transaction on the shared connection, so exactly one caller wins.
        await _db.RunInTransactionAsync(conn =>
        {
            var used = conn.ExecuteScalar<int?>("SELECT Used FROM EmailCodeState WHERE EmailHash = ?", emailHash);
            if (used != 0) return;
            conn.Execute("UPDATE EmailCodeState SET Used = 1 WHERE EmailHash = ?", emailHash);
            won = true;
        });
        return won;
    }

    public async Task DeleteAsync(string emailHash)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM EmailCodeState WHERE EmailHash = ?", emailHash);
    }

    public async Task<int?> TryIncrementRateAsync(string key, DateTimeOffset now, TimeSpan window, int limit)
    {
        await EnsureInitialisedAsync();
        var bucket = now.UtcTicks / window.Ticks;
        var rowKey = $"{key}#{bucket}";
        var expiresAt = new DateTimeOffset((bucket + 2) * window.Ticks, TimeSpan.Zero);
        int? count = null;
        await _db.RunInTransactionAsync(conn =>
        {
            conn.Execute("DELETE FROM RateCounterRow WHERE ExpiresAt < ?", now.UtcTicks - window.Ticks * 2);
            conn.Execute("INSERT OR IGNORE INTO RateCounterRow (Key, Count, ExpiresAt) VALUES (?, 0, ?)", rowKey, expiresAt);
            var changed = conn.Execute("UPDATE RateCounterRow SET Count = Count + 1 WHERE Key = ? AND Count < ?", rowKey, limit);
            if (changed > 0) count = conn.ExecuteScalar<int>("SELECT Count FROM RateCounterRow WHERE Key = ?", rowKey);
        });
        return count;
    }

    public async Task ReleaseRateAsync(string key, DateTimeOffset now, TimeSpan window)
    {
        await EnsureInitialisedAsync();
        var rowKey = $"{key}#{now.UtcTicks / window.Ticks}";
        await _db.ExecuteAsync("UPDATE RateCounterRow SET Count = Count - 1 WHERE Key = ? AND Count > 0", rowKey);
    }

    public async Task ResetAsync()
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM EmailCodeState");
        await _db.ExecuteAsync("DELETE FROM RateCounterRow");
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<EmailCodeState>();
        await _db.CreateTableAsync<RateCounterRow>();
        _initialised = true;
    }
}
