using System.Text.Json;
using Microsoft.Extensions.Logging;

namespace FoodManager.Api.Services;

/// <summary>
/// Records logged events (server exceptions + client-forwarded <c>POST /events</c>) as one
/// structured JSON line at Error level. On Lambda, stdout/ILogger output lands in the function's
/// CloudWatch log group, where the metric filters in <c>infra/monitoring.tf</c> count these lines
/// and alarm on them. Never throws — a logging failure must not break the request (FR-005).
/// </summary>
public class CloudWatchLogEventSink : ITelemetryEventSink
{
    private readonly ILogger<CloudWatchLogEventSink> _logger;

    public CloudWatchLogEventSink(ILogger<CloudWatchLogEventSink> logger)
    {
        _logger = logger;
    }

    public Task TrackAsync(string type, string source, JsonElement payload)
    {
        try
        {
            var line = JsonSerializer.Serialize(new { @event = "logged-event", type, source, payload });
            // The "origin=" token lets infra/monitoring.tf filter client reports (expected, noisy)
            // apart from server errors (page-worthy) with a plain-text pattern.
            var origin = source == "client" ? "client" : "server";
            _logger.LogError("logged-event origin={Origin} {LoggedEvent}", origin, line);
        }
        catch
        {
            // Nothing further to fall back to — swallow so telemetry can't take down the request.
        }

        return Task.CompletedTask;
    }
}
