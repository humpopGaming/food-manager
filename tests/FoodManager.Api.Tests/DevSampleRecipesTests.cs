using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public sealed class DevSampleRecipesTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-devrecipes-{Guid.NewGuid()}.db");

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private static RecipeSearch All() => new(string.Empty, Array.Empty<string>(), Array.Empty<string>(), 0, 50);

    [Fact]
    public async Task Seeds_an_empty_index_once_and_leaves_a_filled_one_alone()
    {
        var repo = new SqliteRecipeRepository(_dbPath);

        await DevSampleRecipes.SeedIfEmptyAsync(repo);
        await DevSampleRecipes.SeedIfEmptyAsync(repo);

        Assert.Equal(DevSampleRecipes.All.Count, (await repo.SearchIndexAsync(All())).Recipes.Count);
        Assert.All(DevSampleRecipes.All, r => Assert.StartsWith("https://example.com/", r.SourceUrl));
        Assert.All(DevSampleRecipes.All, r => Assert.Null(r.Method)); // facts and a link only
    }

    [Fact]
    public async Task Does_not_touch_an_index_that_already_has_recipes()
    {
        var repo = new SqliteRecipeRepository(_dbPath);
        await repo.UpsertIndexedAsync(new FoodManager.Shared.Models.Recipe { Id = "real", Title = "Real", Servings = 1 });

        await DevSampleRecipes.SeedIfEmptyAsync(repo);

        Assert.Equal("real", Assert.Single((await repo.SearchIndexAsync(All())).Recipes).Id);
    }
}
