using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IHouseholdRepository
{
    Task<Household> CreateAsync();
    Task<Household?> GetByIdAsync(Guid id);
}
