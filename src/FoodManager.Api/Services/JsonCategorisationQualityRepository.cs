using System.Security.Cryptography;
using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Local development store: one JSON file, expired rows pruned on each write. Production
/// uses <see cref="DynamoDbCategorisationQualityRepository"/>.</summary>
public sealed class JsonCategorisationQualityRepository(string dataDirectory, TimeProvider? clock = null)
    : ICategorisationQualityRepository
{
    private sealed class Document
    {
        public List<StoredOutcome> Outcomes { get; set; } = [];
        public List<StoredSharedName> SharedNames { get; set; } = [];
        public Dictionary<string, Expiring> Salts { get; set; } = [];
        public Dictionary<string, Expiring> Counters { get; set; } = [];
    }

    private sealed record Expiring(string Value, long ExpiresAtEpoch);

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly string _path = Path.Combine(dataDirectory, "categorisation-quality.json");
    private readonly TimeProvider _clock = clock ?? TimeProvider.System;
    private readonly SemaphoreSlim _lock = new(1, 1);

    public Task AddOutcomeAsync(StoredOutcome outcome) => UpdateAsync(d => { d.Outcomes.Add(outcome); return true; });

    public Task AddSharedNameAsync(StoredSharedName name) => UpdateAsync(d => { d.SharedNames.Add(name); return true; });

    public async Task<IReadOnlyList<StoredOutcome>> ListOutcomesAsync(DateOnly day) =>
        (await ReadAsync()).Outcomes.Where(o => o.Day == day).ToList();

    public async Task<IReadOnlyList<StoredSharedName>> ListSharedNamesAsync(DateOnly day) =>
        (await ReadAsync()).SharedNames.Where(n => n.Day == day).ToList();

    public Task<byte[]> GetOrCreateSaltAsync(DateOnly day) => UpdateAsync(d =>
    {
        var key = day.ToString("yyyy-MM-dd");
        if (!d.Salts.TryGetValue(key, out var salt))
        {
            salt = new Expiring(Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)),
                ICategorisationQualityRepository.ShortLivedExpiry(day));
            d.Salts[key] = salt;
        }
        return Convert.FromBase64String(salt.Value);
    });

    public Task<bool> TryIncrementSenderAsync(DateOnly day, string senderHash, int cap) => UpdateAsync(d =>
    {
        var key = $"{day:yyyy-MM-dd}|{senderHash}";
        var count = d.Counters.TryGetValue(key, out var c) ? int.Parse(c.Value) : 0;
        if (count >= cap) return false;
        d.Counters[key] = new Expiring((count + 1).ToString(), ICategorisationQualityRepository.ShortLivedExpiry(day));
        return true;
    });

    public async Task ResetAsync()
    {
        await _lock.WaitAsync();
        try { File.Delete(_path); }
        finally { _lock.Release(); }
    }

    private async Task<Document> ReadAsync()
    {
        await _lock.WaitAsync();
        try { return await LoadAsync(); }
        finally { _lock.Release(); }
    }

    private async Task<T> UpdateAsync<T>(Func<Document, T> mutate)
    {
        await _lock.WaitAsync();
        try
        {
            var document = await LoadAsync();
            var now = _clock.GetUtcNow().ToUnixTimeSeconds();
            document.Outcomes.RemoveAll(o => o.ExpiresAtEpoch <= now);
            document.SharedNames.RemoveAll(n => n.ExpiresAtEpoch <= now);
            foreach (var map in new[] { document.Salts, document.Counters })
            {
                foreach (var key in map.Where(e => e.Value.ExpiresAtEpoch <= now).Select(e => e.Key).ToList())
                    map.Remove(key);
            }

            var result = mutate(document);
            Directory.CreateDirectory(dataDirectory);
            await File.WriteAllTextAsync(_path, JsonSerializer.Serialize(document, Json));
            return result;
        }
        finally { _lock.Release(); }
    }

    private async Task<Document> LoadAsync() =>
        File.Exists(_path)
            ? JsonSerializer.Deserialize<Document>(await File.ReadAllTextAsync(_path), Json) ?? new Document()
            : new Document();
}
