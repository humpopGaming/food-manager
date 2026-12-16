using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IHouseholdRepository
{
    Task<Household> CreateAsync(string name, string ownerDeviceId);
    Task<Household?> GetByIdAsync(Guid id);

    /// <summary>Renames a household's list (spec 006, FR-021). Any member may call this — renaming
    /// is not owner-restricted, unlike delete.</summary>
    Task UpdateNameAsync(Guid id, string name);

    /// <summary>Replaces the starting badge colours handed to people who join this list.</summary>
    Task UpdateBadgeAsync(Guid id, string color, string? textColor, string? outlineColor);

    /// <summary>Permanently removes the household row. Idempotent — no error if already gone.</summary>
    Task DeleteAsync(Guid id);
}
