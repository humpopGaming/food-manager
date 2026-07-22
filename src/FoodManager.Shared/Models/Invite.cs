using SQLite;

namespace FoodManager.Shared.Models;

public class Invite
{
    [PrimaryKey]
    public Guid Id { get; set; }

    public Guid HouseholdId { get; set; }

    /// <summary>5-digit numeric, zero-padded (e.g. "04821"). Unique only among currently-active
    /// (unredeemed, unexpired) invites — see SqliteInviteRepository's collision-retry generation.</summary>
    public string Code { get; set; } = string.Empty;

    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset ExpiresAt { get; set; }
    public DateTimeOffset? RedeemedAt { get; set; }
    public string? RedeemedByDeviceId { get; set; }
}
