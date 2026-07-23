using SQLite;

namespace FoodManager.Shared.Models;

public class Household
{
    [PrimaryKey]
    public Guid Id { get; set; }

    public DateTimeOffset CreatedAt { get; set; }

    /// <summary>The shared list's display name, set from the sharing device's local list name
    /// at invite-generation time; updated by the rename endpoint (spec 006, FR-021).</summary>
    public string Name { get; set; } = string.Empty;

    /// <summary>The device that shared this list, recorded once at household creation and never
    /// changed afterward — no ownership transfer (spec 006, FR-020).</summary>
    public string OwnerDeviceId { get; set; } = string.Empty;
}
