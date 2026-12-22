using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FoodManager.Api.Services;

/// <summary>The only way a categorisation quality record gets in (spec 033, data-model.md): closed
/// value sets, rounded numbers, fixed patterns, and no unknown property, so no identifier can be
/// smuggled in. Returns null for anything else. A name is checked for safety, never interpreted.</summary>
public static partial class CategorisationRecordValidator
{
    public const int MaxNameLength = 80;

    private static readonly string[] CategoryKeys =
    [
        "produce", "dairy", "bakery", "meat_and_fish", "tinned_and_jarred", "frozen", "drinks", "snacks",
        "household", "uncategorised", "custom",
    ];

    private static readonly string[] Sources = ["correction", "seed", "category_name", "none"];
    private static readonly string[] AddPaths = ["typed", "voice_sync"];
    private static readonly string[] Outcomes = ["accepted", "corrected", "not_sure", "late_correction"];
    private static readonly string[] NameOutcomes = ["corrected", "not_sure_filed", "unfiled"];
    private static readonly string[] CategoriesBuckets = ["1-5", "6-10", "11-20", "21+"];
    private static readonly string[] CorrectionsBuckets = ["0", "1-10", "11-50", "51-200", "201+"];

    private static readonly string[] OutcomeProperties =
    [
        "schema", "outcome", "source", "similarity", "margin", "exactSeedMatch", "modelSha", "seedSha", "addPath",
        "suggestedKey", "fromKey", "toKey", "categoriesBucket", "correctionsBucket", "secondsSinceAdd", "appVersion",
    ];

    private static readonly string[] NameProperties =
    [
        "schema", "name", "outcome", "fromKey", "toKey", "similarity", "source", "exactSeedMatch", "modelSha",
        "seedSha", "addPath", "appVersion",
    ];

    // "unknown": the app could not load its model or seed dictionary, which the report should show.
    [GeneratedRegex(@"^([0-9a-f]{12}|unknown)\z")]
    private static partial Regex Sha();

    [GeneratedRegex(@"^[0-9A-Za-z.+-]{1,32}\z")]
    private static partial Regex AppVersion();

    public static OutcomeData? ParseOutcome(JsonElement json)
    {
        try
        {
            if (!HasOnly(json, OutcomeProperties) || json.GetProperty("schema").GetInt32() != 1) return null;
            var outcome = OneOf(json, "outcome", Outcomes);
            var moved = outcome is "corrected" or "late_correction";
            var seconds = json.GetProperty("secondsSinceAdd").GetInt64();
            if (seconds < 0) return null;
            if (!moved && (json.TryGetProperty("fromKey", out _) || json.TryGetProperty("toKey", out _))) return null;

            return new OutcomeData
            {
                Schema = 1,
                Outcome = outcome,
                Source = OneOf(json, "source", Sources),
                Similarity = Step(json, "similarity"),
                Margin = Step(json, "margin"),
                ExactSeedMatch = json.GetProperty("exactSeedMatch").GetBoolean(),
                ModelSha = Matching(json, "modelSha", Sha()),
                SeedSha = Matching(json, "seedSha", Sha()),
                AddPath = OneOf(json, "addPath", AddPaths),
                SuggestedKey = OneOf(json, "suggestedKey", CategoryKeys),
                FromKey = moved ? OneOf(json, "fromKey", CategoryKeys) : null,
                ToKey = moved ? OneOf(json, "toKey", CategoryKeys) : null,
                CategoriesBucket = OneOf(json, "categoriesBucket", CategoriesBuckets),
                CorrectionsBucket = OneOf(json, "correctionsBucket", CorrectionsBuckets),
                SecondsSinceAdd = seconds,
                AppVersion = Matching(json, "appVersion", AppVersion()),
            };
        }
        catch (Exception e) when (IsBadValue(e))
        {
            return null;
        }
    }

    public static SharedNameData? ParseSharedName(JsonElement json)
    {
        try
        {
            if (!HasOnly(json, NameProperties) || json.GetProperty("schema").GetInt32() != 1) return null;
            var outcome = OneOf(json, "outcome", NameOutcomes);
            var name = json.GetProperty("name").GetString();
            if (name is null || !IsSafeName(name)) return null;
            if (outcome == "unfiled" && json.TryGetProperty("toKey", out _)) return null;

            return new SharedNameData
            {
                Schema = 1,
                Name = name,
                Outcome = outcome,
                FromKey = OneOf(json, "fromKey", CategoryKeys),
                ToKey = outcome == "unfiled" ? null : OneOf(json, "toKey", CategoryKeys),
                Similarity = Step(json, "similarity"),
                Source = OneOf(json, "source", Sources),
                ExactSeedMatch = json.GetProperty("exactSeedMatch").GetBoolean(),
                ModelSha = Matching(json, "modelSha", Sha()),
                SeedSha = Matching(json, "seedSha", Sha()),
                AddPath = OneOf(json, "addPath", AddPaths),
                AppVersion = Matching(json, "appVersion", AppVersion()),
            };
        }
        catch (Exception e) when (IsBadValue(e))
        {
            return null;
        }
    }

    // 1-80 UTF-16 code units of real text: no hidden characters and no unpaired surrogate. The app's
    // SharedNameCleaner applies the same rules.
    private static bool IsSafeName(string name)
    {
        if (name.Length is 0 or > MaxNameLength || string.IsNullOrWhiteSpace(name)) return false;
        for (var i = 0; i < name.Length;)
        {
            if (!Rune.TryGetRuneAt(name, i, out var rune)) return false;
            if (IsJoiner(rune.Value)
                    ? !(IsJoinable(name, i - 1) && IsJoinable(name, i + 1))
                    : IsHidden(rune)) return false;
            i += rune.Utf16SequenceLength;
        }
        return true;
    }

    // By Unicode category, so none is missed, plus the whole tag block (unassigned code points too).
    private static bool IsHidden(Rune rune) =>
        Rune.GetUnicodeCategory(rune) is UnicodeCategory.Control or UnicodeCategory.Format
            or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator
        || rune.Value is >= 0xE0000 and <= 0xE007F;

    // Zero-width non-joiner and joiner: emoji families and Persian or Indic words are spelt with them,
    // between two visible non-ASCII characters. Anywhere else they spell nothing.
    private static bool IsJoiner(int c) => c is 0x200C or 0x200D;

    private static bool IsJoinable(string name, int i) =>
        i >= 0 && i < name.Length && name[i] > '\u007F' && !char.IsWhiteSpace(name[i]) && !IsJoiner(name[i]);

    // What JsonElement throws for a missing property, a wrong kind or an unreadable string.
    private static bool IsBadValue(Exception e) =>
        e is KeyNotFoundException or InvalidOperationException or FormatException;

    private static bool HasOnly(JsonElement json, string[] allowed) =>
        json.ValueKind == JsonValueKind.Object && json.EnumerateObject().All(p => allowed.Contains(p.Name));

    private static string OneOf(JsonElement json, string property, string[] allowed)
    {
        var value = json.GetProperty(property).GetString();
        return value is not null && allowed.Contains(value) ? value : throw new FormatException(property);
    }

    private static string Matching(JsonElement json, string property, Regex pattern)
    {
        var value = json.GetProperty(property).GetString();
        return value is not null && pattern.IsMatch(value) ? value : throw new FormatException(property);
    }

    // 0-1 in steps of 0.05.
    private static double Step(JsonElement json, string property)
    {
        var value = json.GetProperty(property).GetDouble();
        return value is >= 0 and <= 1 && Math.Abs(value * 20 - Math.Round(value * 20)) < 1e-6
            ? value
            : throw new FormatException(property);
    }
}
