using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class JsonCategoryRepositoryTests : IDisposable
{
    private readonly string _tempDir;
    private readonly JsonCategoryRepository _sut;

    public JsonCategoryRepositoryTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        Directory.CreateDirectory(_tempDir);
        _sut = new JsonCategoryRepository(_tempDir);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    [Fact]
    public async Task GetAllAsync_NoFileInDirectory_ReturnsEmptyList()
    {
        var result = await _sut.GetAllAsync();
        Assert.Empty(result);
    }

    [Fact]
    public async Task GetAllAsync_TwoRepositoriesOnDifferentDirectories_AreIsolated()
    {
        var otherDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        Directory.CreateDirectory(otherDir);
        try
        {
            await File.WriteAllTextAsync(
                Path.Combine(otherDir, "categories.json"),
                """{"categories":[{"id":"11111111-1111-1111-1111-111111111111","name":"Dairy","displayOrder":0,"isSystemDefault":false,"createdAt":"2026-01-01T00:00:00Z"}]}""");

            var other = new JsonCategoryRepository(otherDir);

            var sutCategories = await _sut.GetAllAsync();
            var otherCategories = await other.GetAllAsync();

            Assert.Empty(sutCategories);
            Assert.Single(otherCategories);
            Assert.Equal("Dairy", otherCategories[0].Name);
        }
        finally
        {
            Directory.Delete(otherDir, recursive: true);
        }
    }
}
