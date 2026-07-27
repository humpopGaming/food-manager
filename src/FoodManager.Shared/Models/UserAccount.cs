using SQLite;

namespace FoodManager.Shared.Models;

public class UserAccount
{
    [PrimaryKey]
    public Guid Id { get; set; }

    [Indexed(Unique = true)]
    public string GoogleSubject { get; set; } = string.Empty;

    public string Email { get; set; } = string.Empty;

    public string Name { get; set; } = string.Empty;

    /// <summary>The single household whose list voice commands read from/write to (spec 007,
    /// FR-002/FR-009). Null means the account is signed in but hasn't designated a voice list yet
    /// (FR-015/FR-016 — the "linked but no list yet" state).</summary>
    public Guid? DesignatedHouseholdId { get; set; }

    public DateTimeOffset CreatedAt { get; set; }
}
