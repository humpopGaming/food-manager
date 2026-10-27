using SQLite;

namespace FoodManager.Api.Services;

/// <summary>SQLite-backed <see cref="IPlannerRepository"/> for the Local storage backend.</summary>
public class SqlitePlannerRepository : IPlannerRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqlitePlannerRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public class PlannerRow
    {
        [PrimaryKey]
        public Guid AccountId { get; set; }
        public string Json { get; set; } = string.Empty;
        public long Revision { get; set; }
        public DateTimeOffset UpdatedAt { get; set; }
    }

    public async Task<PlannerDocumentRecord?> GetAsync(Guid accountId)
    {
        await EnsureInitialisedAsync();
        var row = await _db.Table<PlannerRow>().Where(r => r.AccountId == accountId).FirstOrDefaultAsync();
        return row is null ? null : new PlannerDocumentRecord(row.Json, row.Revision, row.UpdatedAt);
    }

    public async Task<PlannerDocumentRecord> SaveAsync(Guid accountId, string json, long expectedRevision)
    {
        await EnsureInitialisedAsync();
        PlannerDocumentRecord? saved = null;
        long? conflictAt = null;
        await _db.RunInTransactionAsync(conn =>
        {
            var row = conn.Table<PlannerRow>().Where(r => r.AccountId == accountId).FirstOrDefault();
            var current = row?.Revision ?? 0;
            if (current != expectedRevision) { conflictAt = current; return; }
            var now = DateTimeOffset.UtcNow;
            var next = new PlannerRow { AccountId = accountId, Json = json, Revision = current + 1, UpdatedAt = now };
            conn.InsertOrReplace(next);
            saved = new PlannerDocumentRecord(json, next.Revision, now);
        });
        if (conflictAt is long c) throw new PlannerConflictException(c);
        return saved!;
    }

    public async Task DeleteForAccountAsync(Guid accountId)
    {
        await EnsureInitialisedAsync();
        await _db.ExecuteAsync("DELETE FROM PlannerRow WHERE AccountId = ?", accountId);
    }

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        await EnsureInitialisedAsync();
        if (fromAccountId == toAccountId) return;
        await _db.RunInTransactionAsync(conn =>
        {
            var target = conn.Table<PlannerRow>().Where(r => r.AccountId == toAccountId).FirstOrDefault();
            if (target is null)
                conn.Execute("UPDATE PlannerRow SET AccountId = ? WHERE AccountId = ?", toAccountId, fromAccountId);
            else
                conn.Execute("DELETE FROM PlannerRow WHERE AccountId = ?", fromAccountId);
        });
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<PlannerRow>();
        _initialised = true;
    }
}
