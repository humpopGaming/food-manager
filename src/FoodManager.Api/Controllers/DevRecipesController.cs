using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed record RecipeImportResponse(int Imported, IReadOnlyList<string> Rejected);

/// <summary>Development only: loads scraped recipes (tools/recipe-scraper) into the curated index of
/// a LOCAL API. It answers 404 exactly like an unmapped route anywhere but Development. How the real
/// index is populated in a deployed environment is a separate, maintainer-run step.
/// Indexed recipes are facts plus a link only, so a method or notes are dropped, not stored.</summary>
[ApiController]
public class DevRecipesController : ControllerBase
{
    public const int MaxBatch = 500;

    private readonly IRecipeRepository _recipes;
    private readonly IHostEnvironment _environment;

    public DevRecipesController(IRecipeRepository recipes, IHostEnvironment environment)
    {
        _recipes = recipes;
        _environment = environment;
    }

    [HttpPost("/dev/recipes/import")]
    public async Task<IActionResult> Import([FromBody] List<Recipe>? recipes)
    {
        if (!_environment.IsDevelopment()) return NotFound();
        if (recipes is null || recipes.Count == 0 || recipes.Count > MaxBatch)
            return Problem(title: $"Send between 1 and {MaxBatch} recipes.", statusCode: StatusCodes.Status400BadRequest);

        var imported = 0;
        var rejected = new List<string>();
        foreach (var recipe in recipes)
        {
            var error = RecipeValidation.Error(recipe?.Id ?? string.Empty, recipe);
            if (error is not null) { rejected.Add($"{recipe?.Id}: {error}"); continue; }

            recipe!.Method = null;
            recipe.Notes = null;
            await _recipes.UpsertIndexedAsync(recipe);
            imported++;
        }
        return Ok(new RecipeImportResponse(imported, rejected));
    }
}
