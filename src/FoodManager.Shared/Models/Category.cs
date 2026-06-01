namespace FoodManager.Shared.Models;

public record Category
{
    public Guid Id { get; init; }
    public string Name { get; init; } = string.Empty;
    public int DisplayOrder { get; init; }
    public bool IsSystemDefault { get; init; }
    public DateTimeOffset CreatedAt { get; init; }
}
