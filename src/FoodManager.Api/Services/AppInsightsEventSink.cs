using System.Text.Json;
using Microsoft.ApplicationInsights;
using Microsoft.ApplicationInsights.DataContracts;
using Microsoft.Extensions.Logging;

namespace FoodManager.Api.Services;

/// <summary>
/// Sends logged events to Azure Application Insights rather than persisting them
/// locally. Never inspects <paramref name="payload"/>'s shape beyond serializing it
/// whole, so a new event type needs no change here (FR-003, research.md §9-10).
/// </summary>
public class AppInsightsEventSink : ITelemetryEventSink
{
    private readonly TelemetryClient _telemetryClient;
    private readonly ILogger<AppInsightsEventSink> _logger;

    public AppInsightsEventSink(TelemetryClient telemetryClient, ILogger<AppInsightsEventSink> logger)
    {
        _telemetryClient = telemetryClient;
        _logger = logger;
    }

    public Task TrackAsync(string type, string source, JsonElement payload)
    {
        try
        {
            // TrackEvent is normally fire-and-forget/buffered rather than a synchronous
            // send, but throws synchronously (observed: NullReferenceException) when no
            // ApplicationInsights:ConnectionString is configured (local dev/CI). Swallowing
            // here keeps the sink's "never throws" contract regardless of cause, matching
            // how a real buffered-send failure would already look to callers — but it's
            // logged rather than silently discarded, per the same "loud, not silent" call
            // made for the missing-connection-string case at startup (research.md §9).
            _telemetryClient.TrackEvent(BuildEventTelemetry(type, source, payload));
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Failed to send logged event (type={Type}, source={Source}) to Application Insights.", type, source);
        }

        return Task.CompletedTask;
    }

    // Pure and separately testable: the Application Insights SDK (v3, OpenTelemetry-backed)
    // no longer exposes an ITelemetryChannel seam to intercept what TrackEvent sends, so
    // correctness of the telemetry shape is verified here rather than via a fake channel.
    public static EventTelemetry BuildEventTelemetry(string type, string source, JsonElement payload)
    {
        var telemetry = new EventTelemetry(type);
        telemetry.Properties["type"] = type;
        telemetry.Properties["source"] = source;
        telemetry.Properties["payload"] = payload.GetRawText();
        return telemetry;
    }
}
