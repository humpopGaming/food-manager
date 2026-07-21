using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>
/// Used when no ApplicationInsights:ConnectionString is configured (local dev, CI).
/// The Application Insights SDK itself fails to start when registered without a
/// connection string (observed: host startup throws), so it's never registered in
/// that case — this sink stands in instead so logged events are dropped rather than
/// crashing the server (FR-005).
/// </summary>
public class NoOpTelemetryEventSink : ITelemetryEventSink
{
    public Task TrackAsync(string type, string source, JsonElement payload) => Task.CompletedTask;
}
