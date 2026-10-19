using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IHouseholdRepository
{
    Task<Household> CreateAsync(string name, string ownerDeviceId);
    Task<Household?> GetByIdAsync(Guid id);

    /// <summary>Renames a household's list (spec 006, FR-021). Any member may call this — renaming
    /// is not owner-restricted, unlike delete.</summary>
    Task UpdateNameAsync(Guid id, string name);

    /// <summary>Makes <paramref name="ownerDeviceId"/> the household's owner (spec 031, claiming the
    /// account's voice list for a new device). Changes nothing else. Idempotent, and a no-op — never
    /// a create — for an unknown household.</summary>
    Task SetOwnerAsync(Guid id, string ownerDeviceId);

    /// <summary>Permanently removes the household row. Idempotent — no error if already gone.</summary>
    Task DeleteAsync(Guid id);
}
