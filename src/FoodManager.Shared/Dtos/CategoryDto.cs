namespace FoodManager.Shared.Dtos;

public record CategoryDto(
    Guid Id,
    string Name,
    int DisplayOrder,
    bool IsSystemDefault
);
