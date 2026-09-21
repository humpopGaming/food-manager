using System.Text.Json;
using FoodManager.Api.Services;
using Microsoft.Extensions.Logging;
using Xunit;

namespace FoodManager.Api.Tests;

public class CloudWatchLogEventSinkTests
{
    private sealed class CapturingLogger : ILogger<CloudWatchLogEventSink>
    {
        public List<(LogLevel Level, string Message)> Entries { get; } = new();

        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) =>
            Entries.Add((logLevel, formatter(state, exception)));
    }

    private sealed class ThrowingLogger : ILogger<CloudWatchLogEventSink>
    {
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter) => throw new InvalidOperationException("log failure");
    }

    [Fact]
    public async Task TrackAsync_WritesOneErrorLevelStructuredJsonLine()
    {
        var logger = new CapturingLogger();
        var sink = new CloudWatchLogEventSink(logger);
        var payload = JsonSerializer.SerializeToElement(new { message = "boom", screen = "flutter" });

        await sink.TrackAsync("client-error", "client", payload);

        var entry = Assert.Single(logger.Entries);
        Assert.Equal(LogLevel.Error, entry.Level);
        Assert.StartsWith("logged-event origin=client ", entry.Message);
        using var doc = JsonDocument.Parse(entry.Message["logged-event origin=client ".Length..]);
        Assert.Equal("logged-event", doc.RootElement.GetProperty("event").GetString());
        Assert.Equal("client-error", doc.RootElement.GetProperty("type").GetString());
        Assert.Equal("client", doc.RootElement.GetProperty("source").GetString());
        Assert.Equal("boom", doc.RootElement.GetProperty("payload").GetProperty("message").GetString());
    }

    [Fact]
    public async Task TrackAsync_NonClientSource_IsTaggedOriginServer()
    {
        var logger = new CapturingLogger();
        var sink = new CloudWatchLogEventSink(logger);

        await sink.TrackAsync("server-error", "AlexaController.AddItem", JsonSerializer.SerializeToElement(new { message = "x" }));

        Assert.StartsWith("logged-event origin=server ", Assert.Single(logger.Entries).Message);
    }

    [Fact]
    public async Task TrackAsync_LoggerThrows_DoesNotPropagate()
    {
        var sink = new CloudWatchLogEventSink(new ThrowingLogger());
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var ex = await Record.ExceptionAsync(() => sink.TrackAsync("server-error", "src", payload));

        Assert.Null(ex);
    }
}
