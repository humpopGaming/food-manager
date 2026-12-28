using System.Collections.Concurrent;
using System.Net;
using System.Text;
using System.Text.Json;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.AspNetCoreServer;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Infrastructure;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Spec 033, contracts/shared-names-api.md.</summary>
public sealed class CategorisationSharedNamesControllerTests : IDisposable
{
    private const string Address = "198.51.100.77";
    private const string Name = "Grandma's AUDIT pills =1+1 <b> 🥛";

    private sealed class CapturingProvider : ILoggerProvider, ILogger
    {
        public ConcurrentQueue<string> Messages { get; } = new();
        public ILogger CreateLogger(string categoryName) => this;
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;
        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) => Messages.Enqueue(formatter(state, exception) + exception);
        public void Dispose() { }
    }

    private readonly string _dataDir = Path.Combine(Path.GetTempPath(), $"foodmgr-names-{Guid.NewGuid():N}");
    private readonly CapturingProvider _logs = new();
    private WebApplicationFactory<Program>? _factory;

    public void Dispose()
    {
        _factory?.Dispose();
        try { if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true); } catch (IOException) { }
    }

    private HttpClient Client(int cap = 200)
    {
        _factory = new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseEnvironment("Development");
            b.UseSetting("DataStore:BasePath", _dataDir);
            b.UseSetting("Network:TrustForwardedFor", "true");
            b.UseSetting("CategorisationQuality:SharedNamesPerSenderPerDay", cap.ToString());
            b.ConfigureLogging(l => l.AddProvider(_logs).SetMinimumLevel(LogLevel.Trace));
        });
        var client = _factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Forwarded-For", Address);
        return client;
    }

    private static Task<HttpResponseMessage> Post(HttpClient client, string json) =>
        client.PostAsync("/categorisation/shared-names", new StringContent(json, Encoding.UTF8, "application/json"));

    private static string Body(string name = Name)
    {
        var body = CategorisationRecordValidatorTests.SharedName();
        body["name"] = name;
        return body.ToJsonString();
    }

    private async Task<IReadOnlyList<StoredSharedName>> Stored() =>
        await _factory!.Services.GetRequiredService<ICategorisationQualityRepository>()
            .ListSharedNamesAsync(DateOnly.FromDateTime(DateTime.UtcNow));

    [Fact]
    public async Task AValidNameIsStoredAsItArrived_WithSenderHashAndExpiry()
    {
        var response = await Post(Client(), Body());

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var record = Assert.Single(await Stored());
        Assert.Equal(Name, record.Data.Name);
        Assert.Matches("^[0-9a-f]{16}$", record.SenderHash);
        // The day only, expiry included: a time would tie the name to an analytics event sent with it.
        Assert.Equal(TimeSpan.Zero, record.ReceivedAt.TimeOfDay);
        Assert.Equal(TimeSpan.Zero, record.ReceivedAt.Offset);
        Assert.Equal(record.ReceivedAt.AddDays(90).ToUnixTimeSeconds(), record.ExpiresAtEpoch);
    }

    // API Gateway throttles the exact route key; ASP.NET also matches other spellings, which reach
    // the Lambda through $default.
    [Theory]
    [InlineData("$default", 404)]
    [InlineData("POST /categorisation/shared-names", 201)]
    public async Task BehindApiGatewayOnlyTheThrottledRouteIsServed(string routeKey, int status)
    {
        var http = new DefaultHttpContext();
        http.Request.Body = new MemoryStream(Encoding.UTF8.GetBytes(Body()));
        http.Items[AbstractAspNetCoreFunction.LAMBDA_REQUEST_OBJECT] =
            new APIGatewayHttpApiV2ProxyRequest { RouteKey = routeKey };
        var controller = new CategorisationSharedNamesController(
            new JsonCategorisationQualityRepository(_dataDir), new CategorisationQualityOptions())
        {
            ControllerContext = new ControllerContext { HttpContext = http },
        };

        var result = Assert.IsAssignableFrom<IStatusCodeActionResult>(await controller.Post());

        Assert.Equal(status, result.StatusCode);
    }

    [Fact]
    public async Task ANameThatLooksLikeADateIsNotReshaped()
    {
        await Post(Client(), Body("2026-01-01T10:00:00Z"));

        Assert.Equal("2026-01-01T10:00:00Z", Assert.Single(await Stored()).Data.Name);
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("{}")]
    [InlineData("")]
    public async Task AnInvalidBodyIs400(string json)
    {
        var client = Client();

        Assert.Equal(HttpStatusCode.BadRequest, (await Post(client, json)).StatusCode);
        Assert.Empty(await Stored());
    }

    [Fact]
    public async Task AnUnsafeNameIs400()
    {
        Assert.Equal(HttpStatusCode.BadRequest, (await Post(Client(), Body("a\u202Eb"))).StatusCode);
    }

    [Fact]
    public async Task ABodyOver2KbIs413()
    {
        var response = await Post(Client(), Body(new string('a', 3000)));

        Assert.Equal(HttpStatusCode.RequestEntityTooLarge, response.StatusCode);
    }

    [Fact]
    public async Task PastTheDailyCapIs429()
    {
        var client = Client(cap: 2);
        await Post(client, Body());
        await Post(client, Body());

        var response = await Post(client, Body());

        Assert.Equal(HttpStatusCode.TooManyRequests, response.StatusCode);
        var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync()).RootElement;
        Assert.Equal("sender_daily_cap", body.GetProperty("error").GetString());
        Assert.Equal(2, (await Stored()).Count);
    }

    [Fact]
    public async Task NeitherTheNameNorTheAddressIsEverLogged()
    {
        var client = Client(cap: 1);
        await Post(client, Body());
        await Post(client, Body());
        await Post(client, Body("AUDIT\u202Ename"));
        await Post(client, "AUDIT not json");

        Assert.NotEmpty(_logs.Messages);
        Assert.DoesNotContain(_logs.Messages, m => m.Contains("AUDIT") || m.Contains(Address));
    }
}
