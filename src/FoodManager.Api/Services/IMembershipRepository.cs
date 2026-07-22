using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IMembershipRepository
{
    Task<Membership> CreateAsync(Guid householdId, string deviceId);
    Task<bool> ExistsAsync(Guid householdId, string deviceId);
}
