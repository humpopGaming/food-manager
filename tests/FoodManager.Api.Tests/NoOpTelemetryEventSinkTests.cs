using System.Text.Json;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class NoOpTelemetryEventSinkTests
{
    [Fact]
    public async Task TrackAsync_NeverThrows_RegardlessOfInput()
    {
        var sink = new NoOpTelemetryEventSink();
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var ex = await Record.ExceptionAsync(() => sink.TrackAsync("server-error", "source", payload));

        Assert.Null(ex);
    }
}
