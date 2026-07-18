using System.Text.Json;
using FoodManager.Api.Services;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class ExceptionHandlerLoggingTests
{
    private readonly Mock<IEventRepository> _mockRepository;
    private readonly ServerErrorEventLogger _sut;

    public ExceptionHandlerLoggingTests()
    {
        _mockRepository = new Mock<IEventRepository>();
        _sut = new ServerErrorEventLogger(_mockRepository.Object);
    }

    [Fact]
    public async Task LogAsync_UnhandledException_PersistsServerErrorEvent()
    {
        var exception = new InvalidOperationException("boom");

        await _sut.LogAsync(exception, "/api/shopping-items");

        _mockRepository.Verify(r => r.AppendAsync(
            "server-error",
            "/api/shopping-items",
            It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task LogAsync_ExceptionFromAlexaOrGoogleSource_PersistsServerErrorEventTheSameWay()
    {
        var exception = new InvalidOperationException("webhook failure");

        await _sut.LogAsync(exception, "AlexaController.AddItem");
        await _sut.LogAsync(exception, "GoogleController.AddItem");

        _mockRepository.Verify(r => r.AppendAsync("server-error", "AlexaController.AddItem", It.IsAny<JsonElement>()), Times.Once);
        _mockRepository.Verify(r => r.AppendAsync("server-error", "GoogleController.AddItem", It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task LogAsync_PayloadIncludesMessageTypeAndStackTrace()
    {
        JsonElement capturedPayload = default;
        _mockRepository
            .Setup(r => r.AppendAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()))
            .Callback<string, string, JsonElement>((_, _, payload) => capturedPayload = payload.Clone())
            .ReturnsAsync((string type, string source, JsonElement payload) => new FoodManager.Shared.Models.LoggedEvent
            {
                Id = Guid.NewGuid(),
                Type = type,
                Source = source,
                OccurredAt = DateTimeOffset.UtcNow,
                Payload = payload
            });

        Exception exception;
        try { throw new InvalidOperationException("boom"); }
        catch (Exception ex) { exception = ex; }

        await _sut.LogAsync(exception, "/api/shopping-items");

        Assert.Equal("boom", capturedPayload.GetProperty("message").GetString());
        Assert.Contains("InvalidOperationException", capturedPayload.GetProperty("exceptionType").GetString());
        Assert.False(string.IsNullOrEmpty(capturedPayload.GetProperty("stackTrace").GetString()));
    }

    [Fact]
    public async Task LogAsync_PersistenceThrows_DoesNotPropagate()
    {
        _mockRepository
            .Setup(r => r.AppendAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()))
            .ThrowsAsync(new IOException("disk full"));

        var exception = new InvalidOperationException("boom");

        var ex = await Record.ExceptionAsync(() => _sut.LogAsync(exception, "/api/shopping-items"));

        Assert.Null(ex);
    }
}
