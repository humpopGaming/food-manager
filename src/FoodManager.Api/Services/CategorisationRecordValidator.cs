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
        "suggestedKey", "nearestKey", "fromKey", "toKey", "categoriesBucket", "correctionsBucket", "secondsSinceAdd",
        "appVersion",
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
            // Absent when nothing came close at all (no candidates).
            var hasNearest = json.TryGetProperty("nearestKey", out _);
            if (hasNearest && outcome != "not_sure") return null;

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
                NearestKey = hasNearest ? OneOf(json, "nearestKey", CategoryKeys) : null,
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

    // 1-80 UTF-16 code units of real text and no unpaired surrogate. The rule (data-model.md) says
    // what MAY appear, so a character nobody thought of is refused. The app's SharedNameCleaner
    // applies the same rule, and trims: an outer space would only make a second row that looks the same.
    public static bool IsSafeName(string name)
    {
        if (name.Length is 0 or > MaxNameLength || name[0] == ' ' || name[^1] == ' ') return false;
        var runes = new List<int>(name.Length);
        for (var i = 0; i < name.Length;)
        {
            if (!Rune.TryGetRuneAt(name, i, out var rune)) return false;
            runes.Add(rune.Value);
            i += rune.Utf16SequenceLength;
        }

        var visible = false;
        for (var i = 0; i < runes.Count; i++)
        {
            var c = runes[i];
            if (IsJoiner(c) || IsSelector(c))
            {
                if (!Spells(runes, i)) return false;
                continue;
            }
            var category = CategoryOf(c);
            if (c == ' ') continue;
            if (!IsText(category) || IsInvisible(c)) return false;
            visible |= !IsMark(category);
        }
        return visible;
    }

    private static UnicodeCategory CategoryOf(int c) => Rune.GetUnicodeCategory(new Rune(c));

    private static bool IsLetter(UnicodeCategory c) => c <= UnicodeCategory.OtherLetter;

    private static bool IsMark(UnicodeCategory c) =>
        c is >= UnicodeCategory.NonSpacingMark and <= UnicodeCategory.EnclosingMark;

    private static bool IsSymbol(UnicodeCategory c) =>
        c is >= UnicodeCategory.MathSymbol and <= UnicodeCategory.OtherSymbol;

    // Letters, marks, numbers, punctuation, symbols.
    private static bool IsText(UnicodeCategory c) =>
        c <= UnicodeCategory.OtherNumber
        || c is >= UnicodeCategory.ConnectorPunctuation and <= UnicodeCategory.OtherSymbol;

    // Characters of those categories that draw nothing: what Unicode's Default_Ignorable_Code_Point
    // property (which .NET lacks) holds among them, then the blanks no property names.
    private static bool IsInvisible(int c) =>
        c is 0x034F or (>= 0x115F and <= 0x1160) or (>= 0x17B4 and <= 0x17B5) or (>= 0x180B and <= 0x180D)
            or 0x180F or 0x3164 or (>= 0xFE00 and <= 0xFE0F) or 0xFFA0 or (>= 0xE0100 and <= 0xE01EF)
            or 0x2800 or 0x1D159 or 0x13441 or 0x13442 or 0x16FE4;

    // The only invisible characters ever accepted, and only where they spell something.
    private static bool IsJoiner(int c) => c is 0x200C or 0x200D;

    private static bool IsSelector(int c) => c is 0xFE0E or 0xFE0F;

    // In a script that spells words with joiners.
    private static bool IsInJoinerScript(int c) =>
        c is (>= 0x0600 and <= 0x0DFF) or (>= 0x0F00 and <= 0x109F) or (>= 0x1780 and <= 0x18AF)
        && CategoryOf(c) is var category && (IsLetter(category) || IsMark(category));

    private static bool IsEmoji(int c) => c > 0x7F && IsSymbol(CategoryOf(c));

    // Whether the joiner or selector at i spells something between its neighbours.
    private static bool Spells(List<int> name, int i)
    {
        int At(int j) => j < 0 || j >= name.Count ? 0 : name[j];
        int before = At(i - 1), after = At(i + 1);
        if (IsSelector(name[i]))
        {
            // A text or emoji form of a symbol, or of a keycap's digit.
            return IsEmoji(before)
                || before is 0x203C or 0x2049 or 0x2139 or 0x3030 or 0x303D
                || (after == 0x20E3 && before is (>= '0' and <= '9') or '#' or '*');
        }
        if (IsInJoinerScript(before) && IsInJoinerScript(after)) return true;
        // An emoji sequence; its left part may carry its own selector.
        return name[i] == 0x200D && IsEmoji(before == 0xFE0F ? At(i - 2) : before) && IsEmoji(after);
    }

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
