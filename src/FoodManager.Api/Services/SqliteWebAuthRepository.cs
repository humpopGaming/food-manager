using SQLite;

namespace FoodManager.Api.Services;

public class SqliteWebAuthRepository : IWebAuthRepository
{
    private class WebAuthRecord
    {
        /// <summary><c>{kind}:{sha256(value)}</c>.</summary>
        [PrimaryKey]
        public string Key { get; set; } = string.Empty;
        public string Payload { get; set; } = string.Empty;
        public long ExpiresAtUnixMs { get; set; }
    }

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteWebAuthRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<string> SaveStateAsync(WebAuthState state, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.StateKind, state, ttl ?? WebAuthCodec.StateTtl);

    public Task<WebAuthState?> ConsumeStateAsync(string value) => ConsumeAsync<WebAuthState>(WebAuthCodec.StateKind, value);

    public async Task<string> SaveHandoffAsync(WebAuthHandoff handoff, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.HandoffKind, handoff, ttl ?? WebAuthCodec.HandoffTtl);

    public Task<WebAuthHandoff?> ConsumeHandoffAsync(string value) => ConsumeAsync<WebAuthHandoff>(WebAuthCodec.HandoffKind, value);

    public async Task<string> SaveMergeTicketAsync(MergeTicket ticket, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.TicketKind, ticket, ttl ?? WebAuthCodec.TicketTtl);

    public Task<MergeTicket?> ConsumeMergeTicketAsync(string value) => ConsumeAsync<MergeTicket>(WebAuthCodec.TicketKind, value);

    private async Task<string> SaveAsync<T>(string kind, T payload, TimeSpan ttl)
    {
        await EnsureInitialisedAsync();
        var value = WebAuthCodec.NewValue();
        await _db.InsertAsync(new WebAuthRecord
        {
            Key = $"{kind}:{WebAuthCodec.Hash(value)}",
            Payload = WebAuthCodec.Serialize(payload),
            ExpiresAtUnixMs = DateTimeOffset.UtcNow.Add(ttl).ToUnixTimeMilliseconds(),
        });
        return value;
    }

    private async Task<T?> ConsumeAsync<T>(string kind, string value) where T : class
    {
        await EnsureInitialisedAsync();
        if (string.IsNullOrEmpty(value)) return null;
        var key = $"{kind}:{WebAuthCodec.Hash(value)}";
        WebAuthRecord? record = null;
        // Read and delete under one transaction on the shared connection: exactly one caller gets it.
        await _db.RunInTransactionAsync(conn =>
        {
            record = conn.Find<WebAuthRecord>(key);
            if (record is not null) conn.Delete(record);
            conn.Execute("DELETE FROM WebAuthRecord WHERE ExpiresAtUnixMs < ?", DateTimeOffset.UtcNow.AddHours(-1).ToUnixTimeMilliseconds());
        });
        if (record is null || record.ExpiresAtUnixMs < DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()) return null;
        return WebAuthCodec.Deserialize<T>(record.Payload);
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<WebAuthRecord>();
        _initialised = true;
    }
}
