using SQLite;

namespace FoodManager.Shared.Models;

public class Membership
{
    [PrimaryKey]
    public Guid Id { get; set; }

    [Indexed(Name = "IX_Membership_HouseholdId_DeviceId", Unique = true, Order = 1)]
    public Guid HouseholdId { get; set; }

    [Indexed(Name = "IX_Membership_HouseholdId_DeviceId", Unique = true, Order = 2)]
    public string DeviceId { get; set; } = string.Empty;

    public DateTimeOffset JoinedAt { get; set; }
}
