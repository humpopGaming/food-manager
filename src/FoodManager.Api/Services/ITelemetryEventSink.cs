using System.Text.Json;

namespace FoodManager.Api.Services;

public interface ITelemetryEventSink
{
    Task TrackAsync(string type, string source, JsonElement payload);
}
