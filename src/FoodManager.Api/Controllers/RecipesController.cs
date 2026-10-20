using System.Text.RegularExpressions;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed record RecipePageResponse(IReadOnlyList<Recipe> Recipes, bool HasMore);

public sealed record MyRecipesResponse(IReadOnlyList<Recipe> Own, IReadOnlyList<Recipe> Favourites);

/// <summary>Recipes (#76). Browse over the curated index is public (a signed-out user can browse);
/// the caller's own recipes and favourites need an app session token (<c>Authorization: Bearer</c>).
/// Nothing from a recipe's content is ever logged: titles, ingredients, notes and methods are the
/// user's own data.</summary>
[ApiController]
public class RecipesController : ControllerBase
{
    public const int MaxOwnRecipes = 500;
    public const int MaxFavourites = 2000;
    private const int MaxPageSize = 50;

    private static readonly Regex IdPattern = new("^[A-Za-z0-9_-]{1,80}$", RegexOptions.Compiled);

    private readonly IRecipeRepository _recipes;
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly IUserAccountRepository _userAccounts;

    public RecipesController(
        IRecipeRepository recipes,
        IAppSessionTokenRepository sessionTokens,
        IUserAccountRepository userAccounts)
    {
        _recipes = recipes;
        _sessionTokens = sessionTokens;
        _userAccounts = userAccounts;
    }

    /// <summary>One page of the curated index, ordered by title. <c>q</c> is matched against titles
    /// and ingredients (every word must start a word there); <c>main</c> (any of) and <c>diet</c>
    /// (all of) are comma-separated tags; <c>page</c> is 0-based.</summary>
    [HttpGet("/recipes")]
    public async Task<IActionResult> Search(
        [FromQuery] string? q, [FromQuery] string? main, [FromQuery] string? diet,
        [FromQuery] int page = 0, [FromQuery] int pageSize = 10)
    {
        if (page < 0 || pageSize < 1 || pageSize > MaxPageSize || (q?.Length ?? 0) > 200)
            return Problem(title: "Invalid search.", statusCode: StatusCodes.Status400BadRequest);

        var result = await _recipes.SearchIndexAsync(new RecipeSearch(q ?? string.Empty, Split(main), Split(diet), page, pageSize));
        return Ok(new RecipePageResponse(result.Recipes, result.HasMore));
    }

    [HttpGet("/recipes/{id}")]
    public async Task<IActionResult> Get(string id)
    {
        var recipe = await _recipes.GetIndexedAsync(id);
        return recipe is null
            ? Problem(title: "Recipe not found.", statusCode: StatusCodes.Status404NotFound)
            : Ok(recipe);
    }

    [HttpGet("/users/me/recipes")]
    public async Task<IActionResult> Mine()
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;

        var own = await _recipes.ListOwnAsync(accountId);
        var favourites = await _recipes.ListFavouritesAsync(accountId);
        return Ok(new MyRecipesResponse(own, favourites));
    }

    /// <summary>Adds or replaces one of the caller's own recipes (the id is chosen by the app, so a
    /// retry after a lost reply cannot create a second copy).</summary>
    [HttpPut("/users/me/recipes/{id}")]
    public async Task<IActionResult> SaveOwn(string id, [FromBody] Recipe? recipe)
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;
        if (Validate(id, recipe) is { } invalid) return invalid;

        var mine = await _recipes.ListOwnAsync(accountId);
        if (mine.Count >= MaxOwnRecipes && mine.All(r => r.Id != id))
            return Problem(title: "You have reached the limit of saved recipes.", statusCode: StatusCodes.Status409Conflict);

        await _recipes.SaveOwnAsync(accountId, recipe!);
        return Ok(recipe);
    }

    [HttpDelete("/users/me/recipes/{id}")]
    public async Task<IActionResult> DeleteOwn(string id)
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;

        // Deleting what is already gone is fine: the app wants it gone, and it is.
        await _recipes.DeleteOwnAsync(accountId, id);
        return NoContent();
    }

    /// <summary>Favourites an indexed or own recipe. The favourite keeps a copy of the recipe's facts.</summary>
    [HttpPut("/users/me/favourite-recipes/{id}")]
    public async Task<IActionResult> AddFavourite(string id, [FromBody] Recipe? recipe)
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;
        if (Validate(id, recipe) is { } invalid) return invalid;

        var favourites = await _recipes.ListFavouritesAsync(accountId);
        if (favourites.Count >= MaxFavourites && favourites.All(r => r.Id != id))
            return Problem(title: "You have reached the limit of favourite recipes.", statusCode: StatusCodes.Status409Conflict);

        await _recipes.SetFavouriteAsync(accountId, recipe!, true);
        return Ok(recipe);
    }

    [HttpDelete("/users/me/favourite-recipes/{id}")]
    public async Task<IActionResult> RemoveFavourite(string id)
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;
        if (!IdPattern.IsMatch(id))
            return Problem(title: "Invalid recipe id.", statusCode: StatusCodes.Status400BadRequest);

        await _recipes.SetFavouriteAsync(accountId, new Recipe { Id = id }, false);
        return NoContent();
    }

    private IActionResult? Validate(string id, Recipe? recipe)
    {
        if (!IdPattern.IsMatch(id))
            return Problem(title: "Invalid recipe id.", statusCode: StatusCodes.Status400BadRequest);
        if (recipe is null || recipe.Id != id)
            return Problem(title: "The recipe body is missing or its id does not match.", statusCode: StatusCodes.Status400BadRequest);
        if (string.IsNullOrWhiteSpace(recipe.Title) || recipe.Title.Length > 200)
            return Problem(title: "A title of up to 200 characters is required.", statusCode: StatusCodes.Status400BadRequest);
        if (recipe.Servings is < 1 or > 1000)
            return Problem(title: "Servings must be between 1 and 1000.", statusCode: StatusCodes.Status400BadRequest);
        if (recipe.Ingredients is null || recipe.Ingredients.Count > 200
            || recipe.Ingredients.Any(i => i is null || i.Name is null || i.Name.Length > 200 || (i.Unit?.Length ?? 0) > 40))
            return Problem(title: "Invalid ingredients.", statusCode: StatusCodes.Status400BadRequest);
        if (recipe.Tags is null || recipe.Tags.Count > 30 || recipe.Tags.Any(t => t is null || t.Length > 40))
            return Problem(title: "Invalid tags.", statusCode: StatusCodes.Status400BadRequest);
        if (recipe.PrepMinutes is < 0 or > 100000 || recipe.CookMinutes is < 0 or > 100000)
            return Problem(title: "Invalid times.", statusCode: StatusCodes.Status400BadRequest);
        if ((recipe.Method?.Length ?? 0) > 20000 || (recipe.Notes?.Length ?? 0) > 5000 || (recipe.SourceName?.Length ?? 0) > 200)
            return Problem(title: "Text too long.", statusCode: StatusCodes.Status400BadRequest);
        if (!IsHttpUrlOrNull(recipe.SourceUrl) || !IsHttpUrlOrNull(recipe.ImageUrl))
            return Problem(title: "Links must be http or https addresses.", statusCode: StatusCodes.Status400BadRequest);
        return null;
    }

    private static bool IsHttpUrlOrNull(string? url) =>
        string.IsNullOrEmpty(url)
        || (url.Length <= 2000 && Uri.TryCreate(url, UriKind.Absolute, out var uri)
            && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps));

    private static string[] Split(string? csv) =>
        string.IsNullOrWhiteSpace(csv)
            ? Array.Empty<string>()
            : csv.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Take(20).ToArray();

    private async Task<(Guid AccountId, IActionResult? Unauthorized)> ResolveAccountIdAsync()
    {
        var header = ControllerContext.HttpContext is null ? string.Empty : Request.Headers.Authorization.ToString();
        var bearer = header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase) ? header["Bearer ".Length..].Trim() : null;
        if (string.IsNullOrEmpty(bearer))
            return (Guid.Empty, Problem(title: "A session token is required.", statusCode: StatusCodes.Status401Unauthorized));

        var accountId = await _sessionTokens.ResolveAccountAsync(bearer);
        var account = accountId is null ? null : await _userAccounts.GetByIdAsync(accountId.Value);
        return account is null
            ? (Guid.Empty, Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized))
            : (account.Id, null);
    }
}
