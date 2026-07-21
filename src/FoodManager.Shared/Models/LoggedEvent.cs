using System.Text.Json;

namespace FoodManager.Shared.Models;

public record LoggedEvent
{
    public Guid Id { get; init; }
    public string Type { get; init; } = string.Empty;
    public string Source { get; init; } = string.Empty;
    public DateTimeOffset OccurredAt { get; init; }
    public JsonElement Payload { get; init; }
}
