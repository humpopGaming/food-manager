using System.Text.Json;

namespace FoodManager.Api.Services;

public class ServerErrorEventLogger
{
    private readonly ITelemetryEventSink _sink;

    public ServerErrorEventLogger(ITelemetryEventSink sink)
    {
        _sink = sink;
    }

    public async Task LogAsync(Exception exception, string source)
    {
        try
        {
            var payload = JsonSerializer.SerializeToElement(new
            {
                message = exception.Message,
                exceptionType = exception.GetType().FullName,
                stackTrace = exception.StackTrace
            });
            await _sink.TrackAsync("server-error", source, payload);
        }
        catch
        {
            // A failure while sending must never crash the exception-handling pipeline (FR-005).
        }
    }
}
