using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The dev code sink endpoint is the device suite's only way to read a code with no inbox,
/// so it must exist in Development and be absent everywhere else (contracts/auth-api.md).</summary>
public sealed class DevEmailCodesRegistrationTests : IDisposable
{
    private readonly string _dataDir = Path.Combine(Path.GetTempPath(), $"foodmgr-dev-{Guid.NewGuid()}");
    private readonly List<WebApplicationFactory<Program>> _factories = [];

    public void Dispose()
    {
        foreach (var f in _factories) f.Dispose();
        try { if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true); } catch (IOException) { }
    }

    private HttpClient Client(string environment, string? sender = null)
    {
        var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseEnvironment(environment);
            b.UseSetting("DataStore:BasePath", _dataDir);
            if (sender is not null) b.UseSetting("EmailCode:Sender", sender);
            // Production has no HMAC key / SES here; the endpoint under test must not depend on them.
        });
        _factories.Add(factory);
        return factory.CreateClient();
    }

    private static async Task<HttpResponseMessage> StartThenLatest(HttpClient client, string email)
    {
        var start = await client.PostAsJsonAsync("/auth/email/start", new { email, requestId = "r1" });
        Assert.Equal(HttpStatusCode.Accepted, start.StatusCode);
        return await client.GetAsync($"/dev/email-codes/latest?email={Uri.EscapeDataString(email)}");
    }

    [Fact]
    public async Task Development_ExposesTheLatestCode_AfterAnEmailStart()
    {
        var client = Client("Development");

        var response = await StartThenLatest(client, "dev@example.test");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync();
        Assert.Matches("\"code\":\"\\d{6}\"", body);
    }

    [Fact]
    public async Task Development_UnknownAddress_Is404()
    {
        var client = Client("Development");

        var response = await client.GetAsync("/dev/email-codes/latest?email=nobody%40example.test");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task Production_DoesNotMapTheEndpoint()
    {
        var client = Client("Production");

        var response = await client.GetAsync("/dev/email-codes/latest?email=dev%40example.test");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task Development_WithTheSesSenderForced_DoesNotMapTheEndpoint()
    {
        var client = Client("Development", sender: "Ses");

        var response = await client.GetAsync("/dev/email-codes/latest?email=dev%40example.test");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }
}
