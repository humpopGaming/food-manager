using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Fans a logged event out to every registered <see cref="ITelemetryEventSink"/> (spec
/// 018 FR-001: CloudWatch AND the DynamoDB error table). Each inner sink already swallows its own
/// exceptions (see <see cref="CloudWatchLogEventSink"/>, <see cref="DynamoDbErrorEventSink"/>), so
/// calling them in turn with no shared try/catch means one sink's failure can never suppress
/// another's write (FR-004 — sinks degrade independently, research.md §1).</summary>
public class CompositeTelemetryEventSink : ITelemetryEventSink
{
    private readonly IReadOnlyList<ITelemetryEventSink> _inner;

    public CompositeTelemetryEventSink(IEnumerable<ITelemetryEventSink> inner)
    {
        _inner = inner.ToList();
    }

    public async Task TrackAsync(string type, string source, JsonElement payload)
    {
        foreach (var sink in _inner)
        {
            await sink.TrackAsync(type, source, payload);
        }
    }
}
