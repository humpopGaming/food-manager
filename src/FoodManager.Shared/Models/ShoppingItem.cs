namespace FoodManager.Shared.Models;

public enum ItemSource
{
    Manual,
    Voice
}

public record ShoppingItem
{
    public Guid Id { get; init; }

    private readonly string _name = string.Empty;

    /// <summary>
    /// Trimmed, first letter upper-cased. Done here, not in each client or
    /// entry point, so an item added by voice reads the same as one typed in
    /// the app.
    /// </summary>
    public string Name
    {
        get => _name;
        init
        {
            var trimmed = value?.Trim() ?? string.Empty;
            _name = trimmed.Length == 0 ? trimmed : char.ToUpperInvariant(trimmed[0]) + trimmed[1..];
        }
    }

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
