using System.Text.Json;
using FoodManager.Api.Services;
using Microsoft.ApplicationInsights;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Xunit;

namespace FoodManager.Api.Tests;

public class AppInsightsEventSinkTests
{
    // Microsoft.ApplicationInsights (v3, OpenTelemetry-backed) has no public
    // ITelemetryChannel/processor seam to intercept sent telemetry in a unit test,
    // so telemetry-shape assertions target the pure BuildEventTelemetry helper
    // directly; TrackAsync itself is smoke-tested below via TelemetryClient
    // instances built the same way AddApplicationInsightsTelemetry() wires them in
    // production (a bare `new TelemetryClient(new TelemetryConfiguration())` throws
    // internally regardless of connection string, so tests go through DI).

    [Fact]
    public void BuildEventTelemetry_NamesTheEventAfterType()
    {
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var telemetry = AppInsightsEventSink.BuildEventTelemetry("server-error", "AlexaController.AddItem", payload);

        Assert.Equal("server-error", telemetry.Name);
    }

    [Fact]
    public void BuildEventTelemetry_IncludesTypeSourceAndPayloadAsCustomProperties()
    {
        var payload = JsonSerializer.SerializeToElement(new { message = "boom", count = 3 });

        var telemetry = AppInsightsEventSink.BuildEventTelemetry("client-error", "client", payload);

        Assert.Equal("client-error", telemetry.Properties["type"]);
        Assert.Equal("client", telemetry.Properties["source"]);
        Assert.Contains("\"message\":\"boom\"", telemetry.Properties["payload"]);
        Assert.Contains("\"count\":3", telemetry.Properties["payload"]);
    }

    [Fact]
    public void BuildEventTelemetry_DoesNotInspectPayloadShape_AcceptsArbitraryEventTypes()
    {
        // A previously-unused type/payload shape must work with no sink change (FR-003 / research.md §10).
        var payload = JsonSerializer.SerializeToElement(new { note = "a future event type this sink has never seen before" });

        var telemetry = AppInsightsEventSink.BuildEventTelemetry("corrections-review-placeholder", "client", payload);

        Assert.Equal("corrections-review-placeholder", telemetry.Name);
        Assert.Contains("\"note\":", telemetry.Properties["payload"]);
    }

    [Fact]
    public async Task TrackAsync_WithNoConnectionStringConfigured_DoesNotThrow()
    {
        // Mirrors local dev/CI: no ApplicationInsights:ConnectionString configured. The SDK
        // itself throws internally in this case (observed: NullReferenceException from
        // TrackEvent) rather than the silent no-op one might expect — AppInsightsEventSink
        // is responsible for swallowing that so callers (EventsController, the exception
        // handler) never see it.
        var sink = BuildSink(connectionString: null);
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var ex = await Record.ExceptionAsync(() => sink.TrackAsync("server-error", "/api/shopping-items", payload));

        Assert.Null(ex);
    }

    [Fact]
    public async Task TrackAsync_WithConnectionStringConfigured_DoesNotThrow()
    {
        var sink = BuildSink(connectionString: "InstrumentationKey=00000000-0000-0000-0000-000000000000");
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var ex = await Record.ExceptionAsync(() => sink.TrackAsync("server-error", "/api/shopping-items", payload));

        Assert.Null(ex);
    }

    private static AppInsightsEventSink BuildSink(string? connectionString)
    {
        var configData = new Dictionary<string, string?>();
        if (connectionString is not null)
            configData["ApplicationInsights:ConnectionString"] = connectionString;

        var configuration = new ConfigurationBuilder().AddInMemoryCollection(configData).Build();
        var services = new ServiceCollection();
        services.AddSingleton<IConfiguration>(configuration);
        services.AddLogging();
        services.AddApplicationInsightsTelemetry();
        var provider = services.BuildServiceProvider();

        return new AppInsightsEventSink(
            provider.GetRequiredService<TelemetryClient>(),
            provider.GetRequiredService<ILogger<AppInsightsEventSink>>());
    }
}
