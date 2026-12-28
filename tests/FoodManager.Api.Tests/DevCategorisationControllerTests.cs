using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Spec 033: the Development-only endpoints the device suite and the local report use.</summary>
public sealed class DevCategorisationControllerTests : IDisposable
{
    private readonly string _dataDir = Path.Combine(Path.GetTempPath(), $"foodmgr-devcat-{Guid.NewGuid():N}");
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

    private static JsonObject Seed(string name, string senderHash)
    {
        var body = CategorisationRecordValidatorTests.SharedName();
        body["name"] = name;
        body["senderHash"] = senderHash;
        return body;
    }

    [Fact]
    public async Task SeedExportAndReset()
    {
        var client = Client("Development");
        var outcome = await client.PostAsync("/events", new StringContent(
            $"{{\"type\":\"categorisation-outcome\",\"payload\":{CategorisationRecordValidatorTests.Outcome().ToJsonString()}}}",
            System.Text.Encoding.UTF8, "application/json"));
        Assert.Equal(HttpStatusCode.Created, outcome.StatusCode);
        var seeded = await client.PostAsJsonAsync("/dev/categorisation/seed", Seed("=Crème <b> 🥛", "0000000000000001"));
        Assert.Equal(HttpStatusCode.Created, seeded.StatusCode);

        var export = await client.GetFromJsonAsync<JsonElement>("/dev/categorisation/export?days=2");

        var o = Assert.Single(export.GetProperty("outcomes").EnumerateArray());
        Assert.Equal("dairy", o.GetProperty("suggestedKey").GetString());
        Assert.False(o.TryGetProperty("name", out _));
        Assert.False(o.TryGetProperty("fromKey", out _));
        var n = Assert.Single(export.GetProperty("sharedNames").EnumerateArray());
        Assert.Equal("=Crème <b> 🥛", n.GetProperty("name").GetString());
        Assert.Equal("0000000000000001", n.GetProperty("senderHash").GetString());
        Assert.Equal(DateTime.UtcNow.ToString("yyyy-MM-dd"), n.GetProperty("day").GetString());

        Assert.Equal(HttpStatusCode.NoContent,
            (await client.PostAsync("/dev/categorisation/reset", null)).StatusCode);
        export = await client.GetFromJsonAsync<JsonElement>("/dev/categorisation/export");
        Assert.Equal(0, export.GetProperty("outcomes").GetArrayLength());
        Assert.Equal(0, export.GetProperty("sharedNames").GetArrayLength());
    }

    [Theory]
    [InlineData("""{"name":"milk"}""")]
    [InlineData("""[1]""")]
    public async Task AnInvalidSeedIs400(string json)
    {
        var response = await Client("Development").PostAsync("/dev/categorisation/seed",
            new StringContent(json, System.Text.Encoding.UTF8, "application/json"));

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Theory]
    [InlineData("GET", "/dev/categorisation/export")]
    [InlineData("POST", "/dev/categorisation/reset")]
    [InlineData("POST", "/dev/categorisation/seed")]
    public async Task OutsideDevelopment_Is404(string method, string path)
    {
        var request = new HttpRequestMessage(new HttpMethod(method), path);
        if (method == "POST") request.Content = JsonContent.Create(Seed("milk", "0000000000000001"));

        var response = await Client("Production").SendAsync(request);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }
}
