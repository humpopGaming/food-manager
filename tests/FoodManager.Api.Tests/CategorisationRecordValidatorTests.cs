using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Spec 033, data-model.md "Validation rules".</summary>
public class CategorisationRecordValidatorTests
{
    internal static JsonObject Outcome() => new()
    {
        ["schema"] = 1, ["outcome"] = "accepted", ["source"] = "seed", ["similarity"] = 0.65, ["margin"] = 0.2,
        ["exactSeedMatch"] = false, ["modelSha"] = "0a1b2c3d4e5f", ["seedSha"] = "abcdef012345", ["addPath"] = "typed",
        ["suggestedKey"] = "dairy", ["categoriesBucket"] = "6-10", ["correctionsBucket"] = "1-10",
        ["secondsSinceAdd"] = 3600, ["appVersion"] = "0.1.020+1230",
    };

    internal static JsonObject SharedName() => new()
    {
        ["schema"] = 1, ["name"] = "Oat milk 2L", ["outcome"] = "corrected", ["fromKey"] = "drinks",
        ["toKey"] = "dairy", ["similarity"] = 0.55, ["source"] = "seed", ["exactSeedMatch"] = false,
        ["modelSha"] = "0a1b2c3d4e5f", ["seedSha"] = "abcdef012345", ["addPath"] = "typed",
        ["appVersion"] = "0.1.020+1230",
    };

    private static OutcomeData? Parse(JsonObject json) =>
        CategorisationRecordValidator.ParseOutcome(JsonSerializer.SerializeToElement(json));

    private static SharedNameData? ParseName(JsonObject json) =>
        CategorisationRecordValidator.ParseSharedName(JsonSerializer.SerializeToElement(json));

    private static JsonObject With(JsonObject json, string property, JsonNode? value)
    {
        json[property] = value;
        return json;
    }

    private static JsonObject Without(JsonObject json, string property)
    {
        json.Remove(property);
        return json;
    }

    private static JsonObject Moved(string outcome) =>
        With(With(With(Outcome(), "outcome", outcome), "fromKey", "dairy"), "toKey", "custom");

    [Fact]
    public void ValidOutcomesParse()
    {
        Assert.Equal("dairy", Parse(Outcome())!.SuggestedKey);
        Assert.Equal("custom", Parse(Moved("corrected"))!.ToKey);
        Assert.NotNull(Parse(Moved("late_correction")));
        Assert.NotNull(Parse(With(Outcome(), "outcome", "not_sure")));
    }

    [Fact]
    public void NotSureMayNameTheNearestCategory()
    {
        var notSure = With(Outcome(), "outcome", "not_sure");
        Assert.Null(Parse(notSure)!.NearestKey);
        Assert.Equal("bakery", Parse(With(notSure, "nearestKey", "bakery"))!.NearestKey);
        Assert.Null(Parse(With(notSure, "nearestKey", "Cheese shop")));
    }

    [Theory]
    [InlineData("nearestKey", "\"dairy\"")] // only for not sure
    [InlineData("outcome", "\"maybe\"")]
    [InlineData("source", "\"model\"")]
    [InlineData("addPath", "\"alexa\"")]
    [InlineData("suggestedKey", "\"Cheese shop\"")]
    [InlineData("categoriesBucket", "\"7\"")]
    [InlineData("correctionsBucket", "\"7\"")]
    [InlineData("similarity", "0.63")]
    [InlineData("similarity", "1.05")]
    [InlineData("margin", "-0.05")]
    [InlineData("margin", "\"0.2\"")]
    [InlineData("modelSha", "\"0A1B2C3D4E5F\"")]
    [InlineData("seedSha", "\"abc\"")]
    [InlineData("appVersion", "\"1.0 beta\"")]
    [InlineData("secondsSinceAdd", "-1")]
    [InlineData("secondsSinceAdd", "1.5")]
    [InlineData("exactSeedMatch", "\"false\"")]
    [InlineData("schema", "2")]
    [InlineData("itemName", "\"milk\"")]
    [InlineData("userId", "\"u1\"")]
    [InlineData("fromKey", "\"dairy\"")] // only for a move
    public void AnOutcomeOutsideTheContractIsRefused(string property, string json) =>
        Assert.Null(Parse(With(Outcome(), property, JsonNode.Parse(json))));

    [Theory]
    [InlineData("outcome")]
    [InlineData("similarity")]
    [InlineData("appVersion")]
    [InlineData("suggestedKey")]
    public void AMissingRequiredOutcomePropertyIsRefused(string property) =>
        Assert.Null(Parse(Without(Outcome(), property)));

    [Fact]
    public void AMoveNeedsBothKeys()
    {
        Assert.Null(Parse(Without(Moved("corrected"), "toKey")));
        Assert.Null(Parse(Without(Moved("late_correction"), "fromKey")));
    }

    [Fact]
    public void SomethingThatIsNotAnObjectIsRefused() =>
        Assert.Null(CategorisationRecordValidator.ParseOutcome(JsonDocument.Parse("[1]").RootElement));

    [Fact]
    public void UnknownVersionsAreAccepted_SoAModelFailureStillReachesTheReport()
    {
        Assert.Equal("unknown", Parse(With(With(Outcome(), "modelSha", "unknown"), "seedSha", "unknown"))!.ModelSha);
        Assert.Equal("unknown", ParseName(With(With(SharedName(), "modelSha", "unknown"), "seedSha", "unknown"))!.SeedSha);
        Assert.Null(Parse(With(Outcome(), "modelSha", "Unknown")));
    }

    [Theory]
    [InlineData("Oat milk 2L")]
    [InlineData("=SUM(A1) <script>alert(1)</script>")]
    [InlineData("Crème fraîche 🥛")]
    [InlineData("a")]
    // Joiners that spell something: an emoji family and flag, Persian and Devanagari.
    [InlineData("\U0001F468\u200D\U0001F469\u200D\U0001F467 snacks")]
    [InlineData("\U0001F3F3\uFE0F\u200D\U0001F308")]
    [InlineData("\u0645\u06CC\u200C\u0634\u0648\u062F")]
    [InlineData("\u0915\u094D\u200D\u0937")]
    public void TextIsKeptAsItIs(string name) =>
        Assert.Equal(name, ParseName(With(SharedName(), "name", name))!.Name);

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(" Milk")]
    [InlineData("Milk ")]
    [InlineData("tab\there")]
    [InlineData("nul\u0000")]
    [InlineData("c1\u0085")]
    [InlineData("zero\u200Bwidth")]
    [InlineData("mark\u200F")]
    [InlineData("joiner\u2060")]
    [InlineData("bom\uFEFF")]
    [InlineData("override\u202Eevil")]
    [InlineData("isolate\u2066")]
    [InlineData("line\u2028break")]
    [InlineData("para\u2029break")]
    [InlineData("arabic\u061Cmark")]
    [InlineData("soft\u00ADhyphen")]
    [InlineData("mongolian\u180Evowel")]
    [InlineData("invisible\u2061times")]
    [InlineData("invisible\u2064plus")]
    [InlineData("tag\U000E0041")]
    [InlineData("tag\U000E0001")]
    [InlineData("tag\U000E0000")]
    [InlineData("zero\u200Cwidth")]
    [InlineData("zero\u200Dwidth")]
    [InlineData("\u200Dleading")]
    [InlineData("trailing\u200D")]
    [InlineData("\u0645\u200C\u200C\u0634")]
    [InlineData("\u0645\u200C \u0634")]
    public void AnUnsafeOrEmptyNameIsRefused(string name) =>
        Assert.Null(ParseName(With(SharedName(), "name", name)));

    // The fixtures the app's shared_name_cleaner_test.dart reads too.
    private static string Fixture(string file) => Path.Combine(AppContext.BaseDirectory, "fixtures", file);

    private static HashSet<int> RefusedCodePoints()
    {
        var refused = new HashSet<int>();
        foreach (var line in File.ReadLines(Fixture("refused-ranges.txt")))
        {
            if (line.Length == 0 || line[0] == '#') continue;
            var ends = line.Split('-').Select(h => int.Parse(h, NumberStyles.HexNumber)).ToArray();
            for (var c = ends[0]; c <= ends[^1]; c++) refused.Add(c);
        }
        return refused;
    }

    private static bool Accepts(string name) => CategorisationRecordValidator.IsSafeName(name);

    [Fact]
    public void BetweenTwoLetters_OnlyWhatTheSharedFixtureDoesNotRefuseIsAccepted()
    {
        var refused = RefusedCodePoints();
        var wrong = new List<string>();
        var accepted = 0;
        for (var c = 0; c <= 0x10FFFF; c++)
        {
            if (!Rune.IsValid(c)) continue;
            var accepts = Accepts($"a{new Rune(c)}b");
            var unassigned = Rune.GetUnicodeCategory(new Rune(c)) == UnicodeCategory.OtherNotAssigned;
            if (accepts == (refused.Contains(c) || unassigned)) wrong.Add(c.ToString("X4"));
            if (accepts) accepted++;
        }
        Assert.True(wrong.Count == 0, $"{wrong.Count} code points differ: {string.Join(' ', wrong.Take(20))}");
        Assert.True(accepted > 140_000); // the loop really did let real text through
    }

    [Fact]
    public void WhatTheAppSendsForTheSharedNamesIsAccepted_AndAnythingItWouldChangeIsNot()
    {
        using var document = JsonDocument.Parse(File.ReadAllText(Fixture("names.json")));
        foreach (var c in document.RootElement.EnumerateArray())
        {
            var dirty = c.GetProperty("dirty").GetString()!;
            var clean = c.GetProperty("clean").GetString();
            var shown = string.Join(' ', dirty.EnumerateRunes().Select(r => r.Value.ToString("X4")));
            if (clean is not null)
                Assert.Equal(clean, ParseName(With(SharedName(), "name", clean))?.Name);
            if (clean != dirty)
                Assert.True(!Accepts(dirty), $"accepted {shown}");
        }
    }

    // Every variation selector and both joiners, where each is spelling and where it could only hide.
    [Fact]
    public void ASelectorOrJoinerIsAcceptedOnlyWhereItSpellsSomething()
    {
        string[] spelt = ["\u2764|", "\u203C|", "\u2139|", "\u303D|", "1|\u20E3", "#|\u20E3", "*|\u20E3"];
        string[] hidden = ["a|b", "1|2", "\u00E9|b", "\u725B|\u5976", " |x", "|x", "x|", "+|x", "a|\u20E3"];
        var selectors = Enumerable.Range(0xFE00, 16).Concat(Enumerable.Range(0xE0100, 240)).ToList();
        Assert.Equal(256, selectors.Count);
        foreach (var place in spelt.Concat(hidden))
        {
            var around = place.Split('|');
            foreach (var c in selectors)
            {
                var expected = spelt.Contains(place) && c is 0xFE0E or 0xFE0F;
                Assert.True(expected == Accepts(around[0] + new Rune(c) + around[1]), $"{place} {c:X4}");
            }
        }

        // place -> the joiners accepted there
        var joinerPlaces = new Dictionary<string, int[]>
        {
            ["\u0645|\u0634"] = [0x200C, 0x200D],
            ["\u0915\u094D|\u0937"] = [0x200C, 0x200D],
            ["\u1780|\u1781"] = [0x200C, 0x200D],
            ["\U0001F468|\U0001F469"] = [0x200D],
            ["\U0001F3F3\uFE0F|\U0001F308"] = [0x200D],
            ["a|b"] = [],
            ["\u00E9|\u00E9"] = [],
            ["\u725B|\u5976"] = [],
            ["\u0645|a"] = [],
            ["\u0645|\U0001F469"] = [],
            ["\U0001F468|a"] = [],
            ["\u0660|\u0661"] = [], // Arabic digits are neither letters nor marks
            ["|x"] = [],
            ["x|"] = [],
        };
        foreach (var (place, kept) in joinerPlaces)
        {
            var around = place.Split('|');
            foreach (var c in new[] { 0x200C, 0x200D })
                Assert.True(kept.Contains(c) == Accepts(around[0] + new Rune(c) + around[1]), $"{place} {c:X4}");
        }
    }

    [Fact]
    public void NamesAreAtMost80Characters()
    {
        Assert.NotNull(ParseName(With(SharedName(), "name", new string('a', 80))));
        Assert.Null(ParseName(With(SharedName(), "name", new string('a', 81))));
    }

    [Fact]
    public void AnUnpairedSurrogateIsRefused() =>
        Assert.Null(CategorisationRecordValidator.ParseSharedName(JsonDocument.Parse(
            SharedName().ToJsonString().Replace("Oat milk 2L", "bad\\ud800")).RootElement));

    [Fact]
    public void ToKeyFollowsTheOutcome()
    {
        Assert.Null(ParseName(Without(SharedName(), "toKey")));
        Assert.Null(ParseName(Without(With(SharedName(), "outcome", "not_sure_filed"), "toKey")));
        Assert.Null(ParseName(With(SharedName(), "outcome", "unfiled")));
        Assert.NotNull(ParseName(Without(With(SharedName(), "outcome", "unfiled"), "toKey")));
    }

    [Theory]
    [InlineData("outcome", "\"accepted\"")]
    [InlineData("fromKey", "\"nowhere\"")]
    [InlineData("toKey", "\"nowhere\"")]
    [InlineData("senderHash", "\"0123456789abcdef\"")]
    [InlineData("deviceId", "\"d1\"")]
    [InlineData("name", "12")]
    public void ASharedNameOutsideTheContractIsRefused(string property, string json) =>
        Assert.Null(ParseName(With(SharedName(), property, JsonNode.Parse(json))));
}
