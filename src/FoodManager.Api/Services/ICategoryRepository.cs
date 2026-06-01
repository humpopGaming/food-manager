using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface ICategoryRepository
{
    Task<IReadOnlyList<Category>> GetAllAsync();
    Task<Category?> GetByNameAsync(string name);
    Task<Category?> GetByIdAsync(Guid id);
}
