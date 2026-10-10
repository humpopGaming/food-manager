using SQLite;

namespace FoodManager.Api.Services;

public class SqliteEmailCodeRepository : IEmailCodeRepository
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

    public async Task<int> IncrementAttemptsAsync(string emailHash)
    {
        await EnsureInitialisedAsync();
        var count = 0;
        await _db.RunInTransactionAsync(conn =>
        {
            conn.Execute("UPDATE EmailCodeState SET Attempts = Attempts + 1 WHERE EmailHash = ?", emailHash);
            count = conn.ExecuteScalar<int?>("SELECT Attempts FROM EmailCodeState WHERE EmailHash = ?", emailHash) ?? 0;
        });
        return count;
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

    public async Task<int> IncrementRateAsync(string key, DateTimeOffset now, TimeSpan window)
    {
        await EnsureInitialisedAsync();
        var bucket = now.UtcTicks / window.Ticks;
        var rowKey = $"{key}#{bucket}";
        var expiresAt = new DateTimeOffset((bucket + 2) * window.Ticks, TimeSpan.Zero);
        var count = 0;
        await _db.RunInTransactionAsync(conn =>
        {
            conn.Execute("DELETE FROM RateCounterRow WHERE ExpiresAt < ?", now.UtcTicks - window.Ticks * 2);
            conn.Execute(
                "INSERT INTO RateCounterRow (Key, Count, ExpiresAt) VALUES (?, 1, ?) " +
                "ON CONFLICT(Key) DO UPDATE SET Count = Count + 1",
                rowKey, expiresAt);
            count = conn.ExecuteScalar<int>("SELECT Count FROM RateCounterRow WHERE Key = ?", rowKey);
        });
        return count;
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<EmailCodeState>();
        await _db.CreateTableAsync<RateCounterRow>();
        _initialised = true;
    }
}
