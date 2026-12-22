using FoodManager.Shared.Models;

namespace FoodManager.Shared.Dtos;

/// <summary>An Item on the wire. The app replaces its Items with these after a sync, so anything
/// left out here is lost on the phone (#127): build one with <see cref="From"/>.</summary>
public record ShoppingItemDto(
    Guid Id,
    string Name,
    decimal? Quantity,
    string? Unit,
    Guid CategoryId,
    string CategoryName,
    string Source,
    bool IsPurchased,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    string? Note = null,
    bool IsStruck = false,
    DateTimeOffset? CheckedAt = null
)
{
    public static ShoppingItemDto From(ShoppingItem item, string categoryName) => new(
        item.Id, item.Name, item.Quantity, item.Unit, item.CategoryId, categoryName,
        item.Source.ToString(), item.IsPurchased, item.CreatedAt, item.UpdatedAt,
        item.Note, item.IsStruck, item.CheckedAt);

    /// <summary>The Item a seeding device sent, for storing in a new household.</summary>
    public ShoppingItem ToItem() => new()
    {
        Id = Id,
        Name = Name,
        Quantity = Quantity,
        Unit = Unit,
        CategoryId = CategoryId,
        Source = Enum.TryParse<ItemSource>(Source, ignoreCase: true, out var parsed) ? parsed : ItemSource.Manual,
        IsPurchased = IsPurchased,
        Note = Note,
        IsStruck = IsStruck,
        CheckedAt = CheckedAt,
        CreatedAt = CreatedAt,
        UpdatedAt = UpdatedAt,
    };
}
