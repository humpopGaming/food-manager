namespace FoodManager.Shared.Dtos;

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
    DateTimeOffset UpdatedAt
);
