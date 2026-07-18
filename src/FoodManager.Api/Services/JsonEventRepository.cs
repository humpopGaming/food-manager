using System.Text.Json;
using System.Text.Json.Serialization;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public class JsonEventRepository : IEventRepository
{
    private readonly string _filePath;
    private readonly SemaphoreSlim _lock = new(1, 1);
    private static readonly JsonSerializerOptions _options = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public JsonEventRepository(string dataDirectory)
    {
        _filePath = Path.Combine(dataDirectory, "events.json");
    }

    public async Task<LoggedEvent> AppendAsync(string type, string source, JsonElement payload)
    {
        await _lock.WaitAsync();
        try
        {
            var store = await ReadAsync();
            var toAdd = new LoggedEvent
            {
                Id = Guid.NewGuid(),
                Type = type,
                Source = source,
                OccurredAt = DateTimeOffset.UtcNow,
                Payload = payload.Clone()
            };
            store.Events.Add(toAdd);
            await WriteAsync(store);
            return toAdd;
        }
        finally { _lock.Release(); }
    }

    private async Task<EventStore> ReadAsync()
    {
        if (!File.Exists(_filePath))
            return new EventStore();

        var json = await File.ReadAllTextAsync(_filePath);
        return JsonSerializer.Deserialize<EventStore>(json, _options) ?? new EventStore();
    }

    private async Task WriteAsync(EventStore store)
    {
        var json = JsonSerializer.Serialize(store, _options);
        var dir = Path.GetDirectoryName(_filePath)!;
        if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
        await File.WriteAllTextAsync(_filePath, json);
    }

    private sealed class EventStore
    {
        public List<LoggedEvent> Events { get; set; } = new();
    }
}
