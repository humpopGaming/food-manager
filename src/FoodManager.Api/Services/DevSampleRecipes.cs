using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>A small set of made-up recipes for the Development environment only, so Browse has
/// something to show against a local API. They link to placeholder example.com pages. The real
/// index is built by the scraper tool (P4d) and never comes from here.</summary>
public static class DevSampleRecipes
{
    /// <summary>Adds the samples when the index is empty. Safe to call on every start.</summary>
    public static async Task SeedIfEmptyAsync(IRecipeRepository recipes)
    {
        var existing = await recipes.SearchIndexAsync(new RecipeSearch(string.Empty, Array.Empty<string>(), Array.Empty<string>(), 0, 1));
        if (existing.Recipes.Count > 0) return;
        foreach (var recipe in All) await recipes.UpsertIndexedAsync(recipe);
    }

    private static RecipeIngredient I(double? quantity, string? unit, string name) =>
        new() { Quantity = quantity, Unit = unit, Name = name };

    private static Recipe R(string id, string title, int servings, int prep, int cook, string[] tags, params RecipeIngredient[] ingredients) => new()
    {
        Id = id,
        Title = title,
        Servings = servings,
        PrepMinutes = prep,
        CookMinutes = cook,
        Tags = tags.ToList(),
        Ingredients = ingredients.ToList(),
        SourceName = "Example Kitchen",
        SourceUrl = $"https://example.com/recipes/{id}",
    };

    public static readonly IReadOnlyList<Recipe> All = new[]
    {
        R("dev-lemon-chicken", "Lemon chicken traybake", 4, 15, 40, new[] { "chicken", "gluten-free", "dairy-free" },
            I(800, "g", "chicken thighs"), I(2, null, "lemons"), I(500, "g", "baby potatoes"), I(2, "tbsp", "olive oil")),
        R("dev-beef-chilli", "Slow beef chilli", 6, 20, 120, new[] { "beef", "gluten-free", "dairy-free" },
            I(750, "g", "beef mince"), I(2, null, "tins chopped tomatoes"), I(1, null, "tin kidney beans"), I(2, "tsp", "chilli powder")),
        R("dev-pork-noodles", "Sticky pork noodles", 2, 10, 15, new[] { "pork", "dairy-free" },
            I(300, "g", "pork mince"), I(200, "g", "egg noodles"), I(2, "tbsp", "soy sauce"), I(1, "tbsp", "honey")),
        R("dev-salmon-traybake", "Honey salmon traybake", 2, 10, 20, new[] { "fish", "gluten-free", "dairy-free" },
            I(2, null, "salmon fillets"), I(1, "tbsp", "honey"), I(200, "g", "green beans")),
        R("dev-tomato-pasta", "Simple tomato pasta", 2, 5, 15, new[] { "pasta", "vegetarian", "vegan", "dairy-free" },
            I(200, "g", "spaghetti"), I(1, null, "tin chopped tomatoes"), I(2, null, "garlic cloves"), I(1, "tbsp", "olive oil")),
        R("dev-bean-stew", "Smoky bean stew", 4, 10, 30, new[] { "beans", "vegetarian", "vegan", "gluten-free", "dairy-free" },
            I(2, null, "tins mixed beans"), I(1, null, "onion"), I(1, "tsp", "smoked paprika"), I(1, null, "tin chopped tomatoes")),
        R("dev-veg-curry", "Weeknight vegetable curry", 4, 15, 25, new[] { "vegetarian", "vegan", "gluten-free", "dairy-free" },
            I(1, null, "tin coconut milk"), I(400, "g", "chickpeas"), I(300, "g", "spinach"), I(2, "tbsp", "curry paste")),
        R("dev-mac-cheese", "Baked mac and cheese", 4, 10, 30, new[] { "pasta", "vegetarian" },
            I(300, "g", "macaroni"), I(200, "g", "cheddar"), I(500, "ml", "milk"), I(30, "g", "butter")),
        R("dev-chicken-curry", "Creamy chicken curry", 4, 15, 30, new[] { "chicken", "gluten-free" },
            I(600, "g", "chicken breast"), I(150, "ml", "double cream"), I(2, "tbsp", "curry paste"), I(1, null, "onion")),
        R("dev-fish-tacos", "Crispy fish tacos", 4, 20, 15, new[] { "fish" },
            I(500, "g", "white fish"), I(8, null, "small tortillas"), I(1, null, "lime"), I(100, "g", "red cabbage")),
    };
}
