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

    [Theory]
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
