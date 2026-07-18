using System.Text.Json;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class JsonEventRepositoryTests : IDisposable
{
    private readonly string _tempDir;
    private readonly JsonEventRepository _sut;

    public JsonEventRepositoryTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        Directory.CreateDirectory(_tempDir);
        _sut = new JsonEventRepository(_tempDir);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    [Fact]
    public async Task AppendAsync_ValidEvent_ReturnsEventWithGeneratedIdAndOccurredAt()
    {
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });

        var appended = await _sut.AppendAsync("server-error", "TestController", payload);

        Assert.NotEqual(Guid.Empty, appended.Id);
        Assert.Equal("server-error", appended.Type);
        Assert.Equal("TestController", appended.Source);
        Assert.True(appended.OccurredAt > DateTimeOffset.UtcNow.AddMinutes(-1));
    }

    [Fact]
    public async Task AppendAsync_ValidEvent_PersistsToEventsJsonAcrossInstances()
    {
        var payload = JsonSerializer.SerializeToElement(new { message = "boom" });
        await _sut.AppendAsync("server-error", "TestController", payload);

        var sut2 = new JsonEventRepository(_tempDir);
        var raw = await File.ReadAllTextAsync(Path.Combine(_tempDir, "events.json"));
        using var doc = JsonDocument.Parse(raw);

        var events = doc.RootElement.GetProperty("Events");
        Assert.Equal(1, events.GetArrayLength());
        Assert.Equal("server-error", events[0].GetProperty("Type").GetString());
    }

    [Fact]
    public async Task AppendAsync_MultipleEvents_PreservesInsertionOrder()
    {
        var payload = JsonSerializer.SerializeToElement(new { });

        await _sut.AppendAsync("server-error", "First", payload);
        await _sut.AppendAsync("server-error", "Second", payload);
        await _sut.AppendAsync("server-error", "Third", payload);

        var raw = await File.ReadAllTextAsync(Path.Combine(_tempDir, "events.json"));
        using var doc = JsonDocument.Parse(raw);
        var events = doc.RootElement.GetProperty("Events");

        Assert.Equal("First", events[0].GetProperty("Source").GetString());
        Assert.Equal("Second", events[1].GetProperty("Source").GetString());
        Assert.Equal("Third", events[2].GetProperty("Source").GetString());
    }
}
