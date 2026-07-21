using System.Text.Json;
using FoodManager.Api.Services;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class ExceptionHandlerLoggingTests
{
    private readonly Mock<ITelemetryEventSink> _mockSink;
    private readonly ServerErrorEventLogger _sut;

    public ExceptionHandlerLoggingTests()
    {
        _mockSink = new Mock<ITelemetryEventSink>();
        _sut = new ServerErrorEventLogger(_mockSink.Object);
    }

    [Fact]
    public async Task LogAsync_UnhandledException_SendsServerErrorEvent()
    {
        var exception = new InvalidOperationException("boom");

        await _sut.LogAsync(exception, "/api/shopping-items");

        _mockSink.Verify(s => s.TrackAsync(
            "server-error",
            "/api/shopping-items",
            It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task LogAsync_ExceptionFromAlexaOrGoogleSource_SendsServerErrorEventTheSameWay()
    {
        var exception = new InvalidOperationException("webhook failure");

        await _sut.LogAsync(exception, "AlexaController.AddItem");
        await _sut.LogAsync(exception, "GoogleController.AddItem");

        _mockSink.Verify(s => s.TrackAsync("server-error", "AlexaController.AddItem", It.IsAny<JsonElement>()), Times.Once);
        _mockSink.Verify(s => s.TrackAsync("server-error", "GoogleController.AddItem", It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task LogAsync_PayloadIncludesMessageTypeAndStackTrace()
    {
        JsonElement capturedPayload = default;
        _mockSink
            .Setup(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()))
            .Callback<string, string, JsonElement>((_, _, payload) => capturedPayload = payload.Clone())
            .Returns(Task.CompletedTask);

        Exception exception;
        try { throw new InvalidOperationException("boom"); }
        catch (Exception ex) { exception = ex; }

        await _sut.LogAsync(exception, "/api/shopping-items");

        Assert.Equal("boom", capturedPayload.GetProperty("message").GetString());
        Assert.Contains("InvalidOperationException", capturedPayload.GetProperty("exceptionType").GetString());
        Assert.False(string.IsNullOrEmpty(capturedPayload.GetProperty("stackTrace").GetString()));
    }

    [Fact]
    public async Task LogAsync_SinkThrows_DoesNotPropagate()
    {
        _mockSink
            .Setup(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()))
            .ThrowsAsync(new InvalidOperationException("Application Insights unreachable"));

        var exception = new InvalidOperationException("boom");

        var ex = await Record.ExceptionAsync(() => _sut.LogAsync(exception, "/api/shopping-items"));

        Assert.Null(ex);
    }
}
