using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>One Browse request. <see cref="MainIngredients"/> matches when the recipe carries ANY
/// of the tags; <see cref="Diets"/> only when it carries EVERY one; the groups combine with AND.</summary>
public sealed record RecipeSearch(
    string Query,
    IReadOnlyCollection<string> MainIngredients,
    IReadOnlyCollection<string> Diets,
    int Page,
    int PageSize);

public sealed record RecipeSearchResult(IReadOnlyList<Recipe> Recipes, bool HasMore);

/// <summary>Recipes (#76): the curated index everyone browses, plus each account's own recipes and
/// favourites. Own recipes and favourites are keyed by account and removed with it.</summary>
public interface IRecipeRepository
{
    /// <summary>One page of the curated index, ordered by title (case-insensitive) then id. Every
    /// word of the query must start a word in the title or an ingredient name.</summary>
    Task<RecipeSearchResult> SearchIndexAsync(RecipeSearch search);

    Task<Recipe?> GetIndexedAsync(string id);

    /// <summary>Adds or replaces an indexed recipe (the seed loader and tests; no public endpoint).</summary>
    Task UpsertIndexedAsync(Recipe recipe);

    /// <summary>The account's own recipes, most recently first-saved first (an edit keeps its place).</summary>
    Task<IReadOnlyList<Recipe>> ListOwnAsync(Guid accountId);

    /// <summary>Adds or replaces an own recipe; a replace also refreshes that recipe's favourite copy.</summary>
    Task SaveOwnAsync(Guid accountId, Recipe recipe);

    /// <summary>Removes an own recipe and its favourite copy. False when there was no such recipe.</summary>
    Task<bool> DeleteOwnAsync(Guid accountId, string recipeId);

    /// <summary>Favourites, most recently favourited first. Each keeps a copy of the recipe's facts.</summary>
    Task<IReadOnlyList<Recipe>> ListFavouritesAsync(Guid accountId);

    /// <summary>Adds (or refreshes and moves to the front) or removes a favourite. Idempotent.</summary>
    Task SetFavouriteAsync(Guid accountId, Recipe recipe, bool favourite);

    /// <summary>Removes every own recipe and favourite of the account (account deletion). Idempotent.</summary>
    Task DeleteAllForAccountAsync(Guid accountId);

    /// <summary>Moves the recipes and favourites of <paramref name="fromAccountId"/> to
    /// <paramref name="toAccountId"/> (account merge); where both have the same id the target's wins.
    /// Idempotent.</summary>
    Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId);
}

/// <summary>The search rules both repositories share. Browse text search is deliberately simple
/// (word-prefix match in memory): DynamoDB cannot search text efficiently, so a real index is a
/// pre-release decision (RELEASE-CHECKLIST §7).</summary>
public static class RecipeSearchRules
{
    private static readonly char[] Separators = { ' ', '\t', ',', ';', '.', '-', '/', '(', ')', '\'', '"' };

    public static IReadOnlyList<string> Words(string? text) =>
        (text ?? string.Empty).ToLowerInvariant().Split(Separators, StringSplitOptions.RemoveEmptyEntries);

    public static bool Matches(Recipe recipe, RecipeSearch search)
    {
        var tags = new HashSet<string>(recipe.Tags.Select(t => t.ToLowerInvariant()));
        if (search.MainIngredients.Count > 0 && !search.MainIngredients.Any(m => tags.Contains(m.ToLowerInvariant())))
            return false;
        if (!search.Diets.All(d => tags.Contains(d.ToLowerInvariant()))) return false;

        var queryWords = Words(search.Query);
        if (queryWords.Count == 0) return true;
        var haystack = Words(recipe.Title).Concat(recipe.Ingredients.SelectMany(i => Words(i.Name))).ToList();
        return queryWords.All(q => haystack.Any(w => w.StartsWith(q, StringComparison.Ordinal)));
    }

    public static RecipeSearchResult Page(IEnumerable<Recipe> all, RecipeSearch search)
    {
        var matching = all.Where(r => Matches(r, search))
            .OrderBy(r => r.Title, StringComparer.OrdinalIgnoreCase)
            .ThenBy(r => r.Id, StringComparer.Ordinal)
            .ToList();
        var size = Math.Clamp(search.PageSize, 1, 50);
        var start = Math.Max(search.Page, 0) * size;
        if (start >= matching.Count) return new RecipeSearchResult(Array.Empty<Recipe>(), false);
        var page = matching.Skip(start).Take(size).ToList();
        return new RecipeSearchResult(page, start + page.Count < matching.Count);
    }
}
