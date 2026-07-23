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

    /// <summary>Copied from the redeemed Invite's Label at redemption time (spec 006, FR-030) —
    /// shown in the owner's members drawer instead of a raw device identifier.</summary>
    public string Label { get; set; } = string.Empty;
}
