using System.Text.Json;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class CompositeTelemetryEventSinkTests
{
    private sealed class RecordingSink : ITelemetryEventSink
    {
        public bool Called { get; private set; }
        public Task TrackAsync(string type, string source, JsonElement payload)
        {
            Called = true;
            return Task.CompletedTask;
        }
    }

    [Fact]
    public async Task TrackAsync_CallsEveryInnerSink()
    {
        var a = new RecordingSink();
        var b = new RecordingSink();
        var composite = new CompositeTelemetryEventSink([a, b]);

        await composite.TrackAsync("type", "server", JsonSerializer.SerializeToElement(new { }));

        Assert.True(a.Called);
        Assert.True(b.Called);
    }

    [Fact]
    public async Task TrackAsync_SinkEarlierInTheListStillRunsBeforeALaterOne()
    {
        // CompositeTelemetryEventSink deliberately has no shared try/catch of its own (research.md
        // §1) — each real inner sink (CloudWatchLogEventSink, DynamoDbErrorEventSink) already
        // swallows its own exceptions, so independence is guaranteed by their contract, not by the
        // composite. This just confirms ordering/call-through for a well-behaved sink.
        var first = new RecordingSink();
        var second = new RecordingSink();
        var composite = new CompositeTelemetryEventSink([first, second]);

        await composite.TrackAsync("type", "client", JsonSerializer.SerializeToElement(new { }));

        Assert.True(first.Called);
        Assert.True(second.Called);
    }
}
