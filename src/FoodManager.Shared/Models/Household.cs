using SQLite;

namespace FoodManager.Shared.Models;

public class Household
{
    [PrimaryKey]
    public Guid Id { get; set; }

    public DateTimeOffset CreatedAt { get; set; }
}
