namespace FoodManager.Api.Services;

/// <summary>One validated phase 1 Categorisation outcome (spec 033,
/// contracts/categorisation-outcome-event.md). No Item name, Category name or identifier.</summary>
public sealed record OutcomeData
{
    public required int Schema { get; init; }
    public required string Outcome { get; init; }
    public required string Source { get; init; }
    public required double Similarity { get; init; }
    public required double Margin { get; init; }
    public required bool ExactSeedMatch { get; init; }
    public required string ModelSha { get; init; }
    public required string SeedSha { get; init; }
    public required string AddPath { get; init; }
    public required string SuggestedKey { get; init; }
    public string? NearestKey { get; init; }
    public string? FromKey { get; init; }
    public string? ToKey { get; init; }
    public required string CategoriesBucket { get; init; }
    public required string CorrectionsBucket { get; init; }
    public required long SecondsSinceAdd { get; init; }
    public required string AppVersion { get; init; }
}

/// <summary>One opted-in Item name (contracts/shared-names-api.md). <see cref="Name"/> is user text:
/// stored as it arrived, never interpreted, never logged.</summary>
public sealed record SharedNameData
{
    public required int Schema { get; init; }
    public required string Name { get; init; }
    public required string Outcome { get; init; }
    public required string FromKey { get; init; }
    public string? ToKey { get; init; }
    public required double Similarity { get; init; }
    public required string Source { get; init; }
    public required bool ExactSeedMatch { get; init; }
    public required string ModelSha { get; init; }
    public required string SeedSha { get; init; }
    public required string AddPath { get; init; }
    public required string AppVersion { get; init; }
}

public sealed record StoredOutcome(string Id, DateTimeOffset ReceivedAt, long ExpiresAtEpoch, OutcomeData Data)
{
    public DateOnly Day => DateOnly.FromDateTime(ReceivedAt.UtcDateTime);
}

public sealed record StoredSharedName(
    string Id, DateTimeOffset ReceivedAt, long ExpiresAtEpoch, string SenderHash, SharedNameData Data)
{
    public DateOnly Day => DateOnly.FromDateTime(ReceivedAt.UtcDateTime);

    /// <summary>A new record holding the UTC day only, expiry included: the same details go to
    /// analytics at about the same moment, so a time of day would help tie a name to them.</summary>
    public static StoredSharedName On(DateTimeOffset now, int retentionDays, string senderHash, SharedNameData data)
    {
        var day = new DateTimeOffset(now.UtcDateTime.Date, TimeSpan.Zero);
        return new(Guid.NewGuid().ToString(), day, day.AddDays(retentionDays).ToUnixTimeSeconds(), senderHash, data);
    }
}

/// <summary>Retention and limits (spec 033 D-6, D-7).</summary>
public sealed record CategorisationQualityOptions
{
    public int OutcomeRetentionDays { get; init; } = 90;
    public int SharedNameRetentionDays { get; init; } = 90;
    public int SharedNamesPerSenderPerDay { get; init; } = 200;

    public static CategorisationQualityOptions FromConfiguration(IConfiguration configuration)
    {
        var defaults = new CategorisationQualityOptions();
        int Positive(string key, int fallback) =>
            int.TryParse(configuration[$"CategorisationQuality:{key}"], out var v) && v > 0 ? v : fallback;
        return defaults with
        {
            OutcomeRetentionDays = Positive(nameof(OutcomeRetentionDays), defaults.OutcomeRetentionDays),
            SharedNamesPerSenderPerDay = Positive(nameof(SharedNamesPerSenderPerDay), defaults.SharedNamesPerSenderPerDay),
        };
    }
}

/// <summary>Store for the categorisation quality data (spec 033). Separate from the error pipeline:
/// nothing written here is logged, alarmed on or filed as an issue.</summary>
public interface ICategorisationQualityRepository
{
    Task AddOutcomeAsync(StoredOutcome outcome);
    Task AddSharedNameAsync(StoredSharedName name);
    Task<IReadOnlyList<StoredOutcome>> ListOutcomesAsync(DateOnly day);
    Task<IReadOnlyList<StoredSharedName>> ListSharedNamesAsync(DateOnly day);

    /// <summary>The random salt for <paramref name="day"/>, created on first use. It expires after the
    /// day, so past sender hashes can never be recomputed from an address.</summary>
    Task<byte[]> GetOrCreateSaltAsync(DateOnly day);

    /// <summary>Atomically counts one shared name against the sender's day; false once at
    /// <paramref name="cap"/>.</summary>
    Task<bool> TryIncrementSenderAsync(DateOnly day, string senderHash, int cap);

    /// <summary>Development only (the device suite): forgets everything.</summary>
    Task ResetAsync();

    /// <summary>Salts and counters are kept until the end of the following day.</summary>
    static long ShortLivedExpiry(DateOnly day) =>
        new DateTimeOffset(day.AddDays(2).ToDateTime(TimeOnly.MinValue), TimeSpan.Zero).ToUnixTimeSeconds();
}
