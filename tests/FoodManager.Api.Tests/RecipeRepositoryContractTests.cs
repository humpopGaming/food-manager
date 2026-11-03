using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public abstract class RecipeRepositoryContractTests
{
    protected abstract IRecipeRepository CreateRepository();

    private static Recipe R(string id, string title, string ingredient = "salt", params string[] tags) => new()
    {
        Id = id,
        Title = title,
        Servings = 2,
        Ingredients = { new RecipeIngredient { Quantity = 1, Unit = "cup", Name = ingredient } },
        Tags = tags.ToList(),
    };

    private static RecipeSearch S(string q = "", string[]? main = null, string[]? diets = null, int page = 0, int size = 10) =>
        new(q, main ?? Array.Empty<string>(), diets ?? Array.Empty<string>(), page, size);

    [Fact]
    public async Task Index_RoundTripsEveryField()
    {
        var repo = CreateRepository();
        var id = "idx-" + Guid.NewGuid();
        var recipe = new Recipe
        {
            Id = id, Title = "Lemon chicken", ImageUrl = "https://x/y.jpg", PrepMinutes = 10, CookMinutes = 30,
            Servings = 4, Tags = { "chicken", "gluten-free" }, SourceName = "Site", SourceUrl = "https://site/r",
            Ingredients = { new RecipeIngredient { Quantity = 0.5, Unit = "kg", Name = "chicken" }, new RecipeIngredient { Name = "salt" } },
        };
        await repo.UpsertIndexedAsync(recipe);

        var got = await repo.GetIndexedAsync(id);

        Assert.NotNull(got);
        Assert.Equal("Lemon chicken", got!.Title);
        Assert.Equal(4, got.Servings);
        Assert.Equal(10, got.PrepMinutes);
        Assert.Equal(2, got.Ingredients.Count);
        Assert.Equal(0.5, got.Ingredients[0].Quantity);
        Assert.Null(got.Ingredients[1].Quantity);
        Assert.Equal(new[] { "chicken", "gluten-free" }, got.Tags);
    }

    [Fact]
    public async Task GetIndexed_Unknown_ReturnsNull()
    {
        Assert.Null(await CreateRepository().GetIndexedAsync("nope-" + Guid.NewGuid()));
    }

    [Fact]
    public async Task Search_WordPrefixOnTitleAndIngredients_EveryWordMustMatch()
    {
        var repo = CreateRepository();
        var u = Guid.NewGuid().ToString("N");
        await repo.UpsertIndexedAsync(R("a-" + u, "Zq" + u + " Lemon chicken", "chicken thighs"));
        await repo.UpsertIndexedAsync(R("b-" + u, "Zq" + u + " Tomato soup", "lemon juice"));
        await repo.UpsertIndexedAsync(R("c-" + u, "Zq" + u + " Plain rice", "rice"));

        var title = await repo.SearchIndexAsync(S("zq" + u + " lem"));
        var both = await repo.SearchIndexAsync(S("zq" + u + " lemon chick"));
        var ingredient = await repo.SearchIndexAsync(S("zq" + u + " juice"));

        Assert.Equal(new[] { "a-" + u, "b-" + u }, title.Recipes.Select(r => r.Id));
        Assert.Equal(new[] { "a-" + u }, both.Recipes.Select(r => r.Id));
        Assert.Equal(new[] { "b-" + u }, ingredient.Recipes.Select(r => r.Id));
    }

    [Fact]
    public async Task Search_Filters_MainIsAny_DietIsAll_GroupsAnded()
    {
        var repo = CreateRepository();
        var u = Guid.NewGuid().ToString("N");
        await repo.UpsertIndexedAsync(R("1-" + u, "Zq" + u + " one", "x", "chicken", "gluten-free"));
        await repo.UpsertIndexedAsync(R("2-" + u, "Zq" + u + " two", "x", "beef", "gluten-free", "dairy-free"));
        await repo.UpsertIndexedAsync(R("3-" + u, "Zq" + u + " three", "x", "chicken"));
        var q = "zq" + u;

        var anyMain = await repo.SearchIndexAsync(S(q, main: new[] { "chicken", "beef" }));
        var bothDiets = await repo.SearchIndexAsync(S(q, diets: new[] { "gluten-free", "dairy-free" }));
        var combined = await repo.SearchIndexAsync(S(q, main: new[] { "chicken" }, diets: new[] { "gluten-free" }));

        Assert.Equal(3, anyMain.Recipes.Count);
        Assert.Equal(new[] { "2-" + u }, bothDiets.Recipes.Select(r => r.Id));
        Assert.Equal(new[] { "1-" + u }, combined.Recipes.Select(r => r.Id));
    }

    [Fact]
    public async Task Search_PagesInTitleOrder_AndSaysWhetherThereIsMore()
    {
        var repo = CreateRepository();
        var u = Guid.NewGuid().ToString("N");
        foreach (var n in new[] { "e", "b", "d", "a", "c" })
            await repo.UpsertIndexedAsync(R(n + u, "Zq" + u + " " + n, "x"));
        var q = "zq" + u;

        var p0 = await repo.SearchIndexAsync(S(q, size: 2, page: 0));
        var p1 = await repo.SearchIndexAsync(S(q, size: 2, page: 1));
        var p2 = await repo.SearchIndexAsync(S(q, size: 2, page: 2));
        var p3 = await repo.SearchIndexAsync(S(q, size: 2, page: 3));

        Assert.Equal(new[] { "a" + u, "b" + u }, p0.Recipes.Select(r => r.Id));
        Assert.True(p0.HasMore);
        Assert.Equal(new[] { "c" + u, "d" + u }, p1.Recipes.Select(r => r.Id));
        Assert.True(p1.HasMore);
        Assert.Equal(new[] { "e" + u }, p2.Recipes.Select(r => r.Id));
        Assert.False(p2.HasMore);
        Assert.Empty(p3.Recipes);
        Assert.False(p3.HasMore);
    }

    [Fact]
    public async Task Own_SaveListEditDelete_NewestFirst_EditKeepsPlace_PerAccount()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        var other = Guid.NewGuid();
        await repo.SaveOwnAsync(me, R("o1", "First"));
        await Task.Delay(5);
        await repo.SaveOwnAsync(me, R("o2", "Second"));
        await repo.SaveOwnAsync(other, R("o9", "Theirs"));

        await repo.SaveOwnAsync(me, new Recipe { Id = "o1", Title = "First edited", Servings = 3, Method = "Stir." });
        var mine = await repo.ListOwnAsync(me);

        Assert.Equal(new[] { "o2", "o1" }, mine.Select(r => r.Id));
        Assert.Equal("First edited", mine[1].Title);
        Assert.Equal("Stir.", mine[1].Method);
        Assert.Single(await repo.ListOwnAsync(other));

        Assert.True(await repo.DeleteOwnAsync(me, "o2"));
        Assert.False(await repo.DeleteOwnAsync(me, "o2"));
        Assert.False(await repo.DeleteOwnAsync(other, "o1")); // someone else's id: nothing happens
        Assert.Equal(new[] { "o1" }, (await repo.ListOwnAsync(me)).Select(r => r.Id));
    }

    [Fact]
    public async Task Favourites_AddMovesToFront_RemoveIsIdempotent_PerAccount()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        await repo.SetFavouriteAsync(me, R("f1", "One"), true);
        await Task.Delay(5);
        await repo.SetFavouriteAsync(me, R("f2", "Two"), true);
        await Task.Delay(5);
        await repo.SetFavouriteAsync(me, R("f1", "One again"), true);

        var favs = await repo.ListFavouritesAsync(me);
        Assert.Equal(new[] { "f1", "f2" }, favs.Select(r => r.Id));
        Assert.Equal("One again", favs[0].Title);
        Assert.Empty(await repo.ListFavouritesAsync(Guid.NewGuid()));

        await repo.SetFavouriteAsync(me, R("f1", "One"), false);
        await repo.SetFavouriteAsync(me, R("f1", "One"), false);
        Assert.Equal(new[] { "f2" }, (await repo.ListFavouritesAsync(me)).Select(r => r.Id));
    }

    [Fact]
    public async Task Own_EditRefreshesFavouriteCopy_DeleteRemovesIt()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        await repo.SaveOwnAsync(me, R("o1", "Old"));
        await repo.SetFavouriteAsync(me, R("o1", "Old"), true);
        await repo.SetFavouriteAsync(me, R("idx-1", "Indexed"), true);

        await repo.SaveOwnAsync(me, R("o1", "New"));
        Assert.Equal("New", (await repo.ListFavouritesAsync(me)).Single(r => r.Id == "o1").Title);

        await repo.DeleteOwnAsync(me, "o1");
        Assert.Equal(new[] { "idx-1" }, (await repo.ListFavouritesAsync(me)).Select(r => r.Id));
    }

    [Fact]
    public async Task DeleteAllForAccount_RemovesOwnAndFavourites_LeavesOthersAndIndex()
    {
        var repo = CreateRepository();
        var me = Guid.NewGuid();
        var other = Guid.NewGuid();
        var id = "idx-" + Guid.NewGuid();
        await repo.UpsertIndexedAsync(R(id, "Kept"));
        await repo.SaveOwnAsync(me, R("o1", "Mine"));
        await repo.SetFavouriteAsync(me, R("f1", "Fav"), true);
        await repo.SaveOwnAsync(other, R("o2", "Theirs"));
        await repo.SetFavouriteAsync(other, R("f2", "TheirFav"), true);

        await repo.DeleteAllForAccountAsync(me);
        await repo.DeleteAllForAccountAsync(me); // idempotent

        Assert.Empty(await repo.ListOwnAsync(me));
        Assert.Empty(await repo.ListFavouritesAsync(me));
        Assert.Single(await repo.ListOwnAsync(other));
        Assert.Single(await repo.ListFavouritesAsync(other));
        Assert.NotNull(await repo.GetIndexedAsync(id));
    }

    [Fact]
    public async Task ReassignAccount_MovesRecipes_TargetWinsOnSameId_IsIdempotent()
    {
        var repo = CreateRepository();
        var from = Guid.NewGuid();
        var to = Guid.NewGuid();
        await repo.SaveOwnAsync(from, R("o1", "From one"));
        await repo.SaveOwnAsync(from, R("shared", "From shared"));
        await repo.SaveOwnAsync(to, R("shared", "To shared"));
        await repo.SetFavouriteAsync(from, R("f1", "Fav"), true);

        await repo.ReassignAccountAsync(from, to);
        await repo.ReassignAccountAsync(from, to);

        var own = await repo.ListOwnAsync(to);
        Assert.Equal(new[] { "o1", "shared" }, own.Select(r => r.Id).OrderBy(x => x));
        Assert.Equal("To shared", own.Single(r => r.Id == "shared").Title);
        Assert.Equal(new[] { "f1" }, (await repo.ListFavouritesAsync(to)).Select(r => r.Id));
        Assert.Empty(await repo.ListOwnAsync(from));
        Assert.Empty(await repo.ListFavouritesAsync(from));
    }
}

public sealed class SqliteRecipeRepositoryContractTests : RecipeRepositoryContractTests, IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}.db");
    protected override IRecipeRepository CreateRepository() => new SqliteRecipeRepository(_dbPath);
    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }
}

public sealed class DynamoDbRecipeRepositoryContractTests : RecipeRepositoryContractTests, IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    public DynamoDbRecipeRepositoryContractTests(DynamoDbTestFixture fixture) => _fixture = fixture;
    protected override IRecipeRepository CreateRepository() => new DynamoDbRecipeRepository(_fixture.Provider);
}
