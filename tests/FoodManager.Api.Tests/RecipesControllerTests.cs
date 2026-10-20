using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Real SQLite stores end to end, like the sign-in methods tests.</summary>
public sealed class RecipesControllerTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-recipes-{Guid.NewGuid()}.db");
    private readonly SqliteRecipeRepository _recipes;
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly RecipesController _sut;

    public RecipesControllerTests()
    {
        _recipes = new SqliteRecipeRepository(_dbPath);
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _sut = new RecipesController(_recipes, _sessions, _accounts)
        {
            ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() },
        };
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private async Task<(Guid Id, string Token)> SignIn(string subject)
    {
        var account = await _accounts.GetOrCreateBySignInAsync("email", subject, subject + "@example.com", null);
        return (account.Id, await _sessions.IssueAsync(account.Id));
    }

    private void Bearer(string? token)
    {
        _sut.ControllerContext.HttpContext!.Request.Headers.Authorization = token is null ? default : $"Bearer {token}";
    }

    private static Recipe R(string id, string title = "Soup") => new()
    {
        Id = id, Title = title, Servings = 2,
        Ingredients = { new RecipeIngredient { Quantity = 1, Unit = "cup", Name = "water" } },
    };

    private static int Status(IActionResult r) => r switch
    {
        ObjectResult o => o.StatusCode ?? 200,
        StatusCodeResult s => s.StatusCode,
        _ => 200,
    };

    // ── Browse is public ───────────────────────────────────────────────────────

    [Fact]
    public async Task Search_NeedsNoSignIn_AndPagesTheIndex()
    {
        foreach (var n in new[] { "a", "b", "c" })
            await _recipes.UpsertIndexedAsync(R("i-" + n, "Dish " + n));

        var result = Assert.IsType<OkObjectResult>(await _sut.Search("dish", null, null, 0, 2));

        var page = Assert.IsType<RecipePageResponse>(result.Value);
        Assert.Equal(new[] { "i-a", "i-b" }, page.Recipes.Select(r => r.Id));
        Assert.True(page.HasMore);
    }

    [Fact]
    public async Task Search_ParsesCommaSeparatedFilters()
    {
        var chicken = R("i-1", "One"); chicken.Tags = new() { "chicken", "vegan" };
        var beef = R("i-2", "Two"); beef.Tags = new() { "beef" };
        await _recipes.UpsertIndexedAsync(chicken);
        await _recipes.UpsertIndexedAsync(beef);

        var any = Assert.IsType<RecipePageResponse>(Assert.IsType<OkObjectResult>(await _sut.Search(null, "chicken, beef", null, 0, 10)).Value);
        var diet = Assert.IsType<RecipePageResponse>(Assert.IsType<OkObjectResult>(await _sut.Search(null, null, "vegan", 0, 10)).Value);

        Assert.Equal(2, any.Recipes.Count);
        Assert.Equal(new[] { "i-1" }, diet.Recipes.Select(r => r.Id));
    }

    [Theory]
    [InlineData(-1, 10)]
    [InlineData(0, 0)]
    [InlineData(0, 51)]
    public async Task Search_BadPaging_Is400(int page, int size)
    {
        Assert.Equal(400, Status(await _sut.Search(null, null, null, page, size)));
    }

    [Fact]
    public async Task Get_KnownIsOk_UnknownIs404()
    {
        await _recipes.UpsertIndexedAsync(R("i-1"));

        Assert.IsType<OkObjectResult>(await _sut.Get("i-1"));
        Assert.Equal(404, Status(await _sut.Get("nope")));
    }

    // ── Own recipes and favourites need a session token ────────────────────────

    [Fact]
    public async Task AccountEndpoints_WithoutOrWithRevokedToken_Are401()
    {
        var (_, token) = await SignIn("a");
        await _sessions.RevokeAsync(token);

        foreach (var t in new string?[] { null, token, "unknown" })
        {
            Bearer(t);
            Assert.Equal(401, Status(await _sut.Mine()));
            Assert.Equal(401, Status(await _sut.SaveOwn("r1", R("r1"))));
            Assert.Equal(401, Status(await _sut.DeleteOwn("r1")));
            Assert.Equal(401, Status(await _sut.AddFavourite("r1", R("r1"))));
            Assert.Equal(401, Status(await _sut.RemoveFavourite("r1")));
        }
    }

    [Fact]
    public async Task SaveOwn_ThenMine_ThenEdit_ThenDelete()
    {
        var (id, token) = await SignIn("a");
        Bearer(token);

        Assert.IsType<OkObjectResult>(await _sut.SaveOwn("r1", R("r1", "First")));
        var edited = R("r1", "First edited"); edited.Method = "Stir.";
        Assert.IsType<OkObjectResult>(await _sut.SaveOwn("r1", edited));

        var mine = Assert.IsType<MyRecipesResponse>(Assert.IsType<OkObjectResult>(await _sut.Mine()).Value);
        Assert.Equal("First edited", Assert.Single(mine.Own).Title);
        Assert.Equal("Stir.", mine.Own[0].Method);

        Assert.IsType<NoContentResult>(await _sut.DeleteOwn("r1"));
        Assert.IsType<NoContentResult>(await _sut.DeleteOwn("r1")); // already gone is fine
        Assert.Empty(await _recipes.ListOwnAsync(id));
    }

    [Fact]
    public async Task OneAccountNeverSeesOrTouchesAnothers()
    {
        var (_, a) = await SignIn("a");
        var (_, b) = await SignIn("b");
        Bearer(a);
        await _sut.SaveOwn("r1", R("r1", "A's"));
        await _sut.AddFavourite("f1", R("f1"));

        Bearer(b);
        var mine = Assert.IsType<MyRecipesResponse>(Assert.IsType<OkObjectResult>(await _sut.Mine()).Value);
        Assert.Empty(mine.Own);
        Assert.Empty(mine.Favourites);
        await _sut.DeleteOwn("r1");
        await _sut.RemoveFavourite("f1");

        Bearer(a);
        mine = Assert.IsType<MyRecipesResponse>(Assert.IsType<OkObjectResult>(await _sut.Mine()).Value);
        Assert.Single(mine.Own);
        Assert.Single(mine.Favourites);
    }

    [Fact]
    public async Task Favourites_AddAndRemove_KeepACopyOfTheFacts()
    {
        var (_, token) = await SignIn("a");
        Bearer(token);

        Assert.IsType<OkObjectResult>(await _sut.AddFavourite("i-1", R("i-1", "Indexed")));
        var mine = Assert.IsType<MyRecipesResponse>(Assert.IsType<OkObjectResult>(await _sut.Mine()).Value);
        Assert.Equal("Indexed", Assert.Single(mine.Favourites).Title);

        Assert.IsType<NoContentResult>(await _sut.RemoveFavourite("i-1"));
        mine = Assert.IsType<MyRecipesResponse>(Assert.IsType<OkObjectResult>(await _sut.Mine()).Value);
        Assert.Empty(mine.Favourites);
    }

    // ── Validation ─────────────────────────────────────────────────────────────

    public static IEnumerable<object[]> BadRecipes()
    {
        Recipe Make(Action<Recipe> change) { var r = R("r1"); change(r); return r; }
        yield return new object[] { Make(r => r.Title = "  ") };
        yield return new object[] { Make(r => r.Title = new string('x', 201)) };
        yield return new object[] { Make(r => r.Servings = 0) };
        yield return new object[] { Make(r => r.Servings = 1001) };
        yield return new object[] { Make(r => r.Id = "other") };
        yield return new object[] { Make(r => r.Ingredients = Enumerable.Range(0, 201).Select(_ => new RecipeIngredient { Name = "x" }).ToList()) };
        yield return new object[] { Make(r => r.Ingredients[0].Name = new string('x', 201)) };
        yield return new object[] { Make(r => r.Tags = Enumerable.Range(0, 31).Select(i => "t" + i).ToList()) };
        yield return new object[] { Make(r => r.PrepMinutes = -1) };
        yield return new object[] { Make(r => r.Method = new string('x', 20001)) };
        yield return new object[] { Make(r => r.Notes = new string('x', 5001)) };
        yield return new object[] { Make(r => r.SourceUrl = "javascript:alert(1)") };
        yield return new object[] { Make(r => r.ImageUrl = "file:///etc/passwd") };
    }

    [Theory]
    [MemberData(nameof(BadRecipes))]
    public async Task SaveOwnAndFavourite_InvalidRecipe_Is400_AndStoresNothing(Recipe bad)
    {
        var (id, token) = await SignIn("a");
        Bearer(token);

        Assert.Equal(400, Status(await _sut.SaveOwn("r1", bad)));
        Assert.Equal(400, Status(await _sut.AddFavourite("r1", bad)));

        Assert.Empty(await _recipes.ListOwnAsync(id));
        Assert.Empty(await _recipes.ListFavouritesAsync(id));
    }

    [Theory]
    [InlineData("has space")]
    [InlineData("a/b")]
    public async Task BadIdsAre400(string badId)
    {
        var (_, token) = await SignIn("a");
        Bearer(token);

        Assert.Equal(400, Status(await _sut.SaveOwn(badId, R(badId))));
        Assert.Equal(400, Status(await _sut.RemoveFavourite(badId)));
        Assert.Equal(400, Status(await _sut.SaveOwn("r1", null)));
    }

    [Fact]
    public async Task SaveOwn_AtTheLimit_Is409_ButEditingAnExistingOneIsStillAllowed()
    {
        var (id, token) = await SignIn("a");
        Bearer(token);
        for (var i = 0; i < RecipesController.MaxOwnRecipes; i++)
            await _recipes.SaveOwnAsync(id, R("r" + i));

        Assert.Equal(409, Status(await _sut.SaveOwn("extra", R("extra"))));
        Assert.IsType<OkObjectResult>(await _sut.SaveOwn("r0", R("r0", "Edited")));
    }

    // ── Account deletion and merge ─────────────────────────────────────────────

    [Fact]
    public async Task DeletingTheAccount_RemovesItsRecipesAndFavourites_ButNotOthers()
    {
        var (id, token) = await SignIn("a");
        var (otherId, _) = await SignIn("b");
        await _recipes.SaveOwnAsync(id, R("r1"));
        await _recipes.SetFavouriteAsync(id, R("f1"), true);
        await _recipes.SaveOwnAsync(otherId, R("r2"));

        var controller = new UserAccountsController(
            _accounts, new Mock<IHouseholdRepository>().Object, new Mock<IMembershipRepository>().Object,
            new Mock<IHouseholdShoppingDataFactory>().Object, new Mock<IGoogleIdentityService>().Object,
            new Mock<IAlexaOAuthTokenRepository>().Object, NullLogger<UserAccountsController>.Instance,
            _sessions, null, null, _recipes);
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        controller.ControllerContext = new ControllerContext { HttpContext = ctx };

        Assert.IsType<NoContentResult>(await controller.DeleteAccount());

        Assert.Empty(await _recipes.ListOwnAsync(id));
        Assert.Empty(await _recipes.ListFavouritesAsync(id));
        Assert.Single(await _recipes.ListOwnAsync(otherId));
    }

    [Fact]
    public async Task MergingAccounts_BringsTheSourcesRecipesToTheTarget()
    {
        var (target, _) = await SignIn("target");
        var (source, _) = await SignIn("source");
        await _recipes.SaveOwnAsync(source, R("r1", "From source"));
        await _recipes.SetFavouriteAsync(source, R("f1"), true);
        var merge = new AccountMergeService(
            _accounts, new SqliteSignInMethodRepository(_dbPath), _sessions,
            new SqliteAlexaOAuthTokenRepository(_dbPath), new SqliteMembershipRepository(_dbPath), _recipes);

        await merge.MergeAsync(target, source);

        Assert.Equal(new[] { "r1" }, (await _recipes.ListOwnAsync(target)).Select(r => r.Id));
        Assert.Equal(new[] { "f1" }, (await _recipes.ListFavouritesAsync(target)).Select(r => r.Id));
        Assert.Empty(await _recipes.ListOwnAsync(source));
    }
}
