using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The recipe import loads the scraper's output into a local API only: it must work in
/// Development and be absent (a plain 404) everywhere else.</summary>
public sealed class DevRecipesImportTests : IDisposable
{
    private readonly string _dataDir = Path.Combine(Path.GetTempPath(), $"foodmgr-import-{Guid.NewGuid()}");
    private readonly List<WebApplicationFactory<Program>> _factories = [];

    public void Dispose()
    {
        foreach (var f in _factories) f.Dispose();
        try { if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true); } catch (IOException) { }
    }

    private HttpClient Client(string environment)
    {
        var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseEnvironment(environment);
            b.UseSetting("DataStore:BasePath", _dataDir);
        });
        _factories.Add(factory);
        return factory.CreateClient();
    }

    private static object Good(string id) => new
    {
        id, title = "Imported " + id, servings = 4, tags = new[] { "chicken" },
        ingredients = new[] { new { quantity = 2.0, unit = "cups", name = "rice" } },
        sourceName = "Made Up Kitchen", sourceUrl = "https://madeup.example.com/" + id,
        method = "A method that must not be kept.", notes = "Nor these notes.",
    };

    [Fact]
    public async Task Development_ImportsRecipes_ThatThenAppearInBrowse_WithoutMethodOrNotes()
    {
        var client = Client("Development");

        var response = await client.PostAsJsonAsync("/dev/recipes/import", new[] { Good("ix-aaa"), Good("ix-bbb") });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(2, body.GetProperty("imported").GetInt32());
        Assert.Equal(0, body.GetProperty("rejected").GetArrayLength());

        var one = await (await client.GetAsync("/recipes/ix-aaa")).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Imported ix-aaa", one.GetProperty("title").GetString());
        Assert.Equal(JsonValueKind.Null, one.GetProperty("method").ValueKind);
        Assert.Equal(JsonValueKind.Null, one.GetProperty("notes").ValueKind);
        var search = await client.GetStringAsync("/recipes?q=imported&pageSize=10");
        Assert.Contains("ix-bbb", search);
    }

    [Fact]
    public async Task Importing_TheSameIdAgain_UpdatesRatherThanDuplicates()
    {
        var client = Client("Development");
        await client.PostAsJsonAsync("/dev/recipes/import", new[] { Good("ix-same") });
        await client.PostAsJsonAsync("/dev/recipes/import", new[] { Good("ix-same") });

        var search = await client.GetFromJsonAsync<JsonElement>("/recipes?q=imported+ix-same&pageSize=10");

        Assert.Equal(1, search.GetProperty("recipes").GetArrayLength());
    }

    [Fact]
    public async Task AnInvalidRecipeIsRejectedByName_TheGoodOnesStillLoad()
    {
        var client = Client("Development");
        var bad = new { id = "ix-bad", title = "", servings = 2, ingredients = Array.Empty<object>() };

        var response = await client.PostAsJsonAsync("/dev/recipes/import", new object[] { Good("ix-ok"), bad });

        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(1, body.GetProperty("imported").GetInt32());
        Assert.StartsWith("ix-bad:", body.GetProperty("rejected")[0].GetString());
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/recipes/ix-ok")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync("/recipes/ix-bad")).StatusCode);
    }

    [Fact]
    public async Task AnEmptyOrOversizedBatchIs400()
    {
        var client = Client("Development");

        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/dev/recipes/import", Array.Empty<object>())).StatusCode);
        var tooMany = Enumerable.Range(0, 501).Select(i => Good("ix-" + i)).ToArray();
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/dev/recipes/import", tooMany)).StatusCode);
    }

    [Theory]
    [InlineData("Production")]
    [InlineData("Staging")]
    public async Task OutsideDevelopment_TheEndpointDoesNotExist(string environment)
    {
        var client = Client(environment);

        var response = await client.PostAsJsonAsync("/dev/recipes/import", new[] { Good("ix-nope") });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync("/recipes/ix-nope")).StatusCode);
    }
}
