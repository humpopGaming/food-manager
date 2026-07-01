using SQLite;

namespace FoodManager.Shared.Models;

public class CategoryCorrection
{
    [PrimaryKey, AutoIncrement]
    public int Id { get; set; }

    public string ItemName { get; set; } = string.Empty;
    public Guid OriginalCategoryId { get; set; }
    public Guid CorrectedCategoryId { get; set; }
    public DateTimeOffset Timestamp { get; set; }
}
