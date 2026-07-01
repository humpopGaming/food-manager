using FoodManager.Shared.Models;

namespace FoodManager.Shared.Services;

public interface ICategoryService
{
    Task<IReadOnlyList<Category>> GetAllOrderedAsync();
    Task<Category> AddAsync(Category category);
    Task<Category> UpdateAsync(Category category);
    Task DeleteAsync(Guid id);
    Task ReorderAsync(IList<Guid> orderedIds);
}
