namespace FoodManager.Shared.Models;

public enum ItemSource
{
    Manual,
    Voice
}

public record ShoppingItem
{
    public Guid Id { get; init; }
    public string Name { get; init; } = string.Empty;
    public decimal? Quantity { get; init; }
    public string? Unit { get; init; }
    public Guid CategoryId { get; init; }
    public ItemSource Source { get; init; }
    public bool IsPurchased { get; init; }
    public bool IsStruck { get; init; }
    public string? Note { get; init; }
    public DateTimeOffset? CheckedAt { get; init; }
    public DateTimeOffset CreatedAt { get; init; }
    public DateTimeOffset UpdatedAt { get; init; }
}
