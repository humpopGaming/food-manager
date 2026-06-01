using System.Text.Json;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public class JsonCategoryRepository : ICategoryRepository
{
    private readonly string _categoriesFilePath;
    private IReadOnlyList<Category>? _cache;
    private readonly SemaphoreSlim _lock = new(1, 1);

    private static readonly JsonSerializerOptions JsonOptions =
        new() { PropertyNameCaseInsensitive = true };

    public JsonCategoryRepository(string dataDirectory)
    {
        _categoriesFilePath = Path.Combine(dataDirectory, "categories.json");
    }

    private async Task<IReadOnlyList<Category>> LoadAsync()
    {
        if (_cache is not null) return _cache;

        await _lock.WaitAsync();
        try
        {
            if (_cache is not null) return _cache;

            if (!File.Exists(_categoriesFilePath))
                return _cache = [];

            await using var stream = File.OpenRead(_categoriesFilePath);
            var store = await JsonSerializer.DeserializeAsync<CategoryStore>(stream, JsonOptions);
            _cache = store?.Categories?.AsReadOnly() ?? (IReadOnlyList<Category>)[];
            return _cache;
        }
        finally
        {
            _lock.Release();
        }
    }

    public async Task<IReadOnlyList<Category>> GetAllAsync() => await LoadAsync();

    public async Task<Category?> GetByNameAsync(string name)
    {
        var all = await LoadAsync();
        return all.FirstOrDefault(c => c.Name.Equals(name, StringComparison.OrdinalIgnoreCase));
    }

    public async Task<Category?> GetByIdAsync(Guid id)
    {
        var all = await LoadAsync();
        return all.FirstOrDefault(c => c.Id == id);
    }

    private sealed class CategoryStore
    {
        public List<Category> Categories { get; set; } = [];
    }
}
