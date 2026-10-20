namespace FoodManager.Shared.Models;

/// <summary>One ingredient line: an optional amount and unit, then the name ("500 g chicken thighs").</summary>
public class RecipeIngredient
{
    public double? Quantity { get; set; }
    public string? Unit { get; set; }
    public string Name { get; set; } = string.Empty;
}

/// <summary>A recipe (#76), shaped like the app's <c>Recipe</c>. Indexed recipes carry facts plus a
/// link only; <see cref="Method"/> exists only on the user's own recipes.</summary>
public class Recipe
{
    public string Id { get; set; } = string.Empty;
    public string Title { get; set; } = string.Empty;
    public string? ImageUrl { get; set; }
    public int? PrepMinutes { get; set; }
    public int? CookMinutes { get; set; }
    public int Servings { get; set; } = 1;
    public List<RecipeIngredient> Ingredients { get; set; } = new();
    public List<string> Tags { get; set; } = new();
    public string? SourceName { get; set; }
    public string? SourceUrl { get; set; }
    public string? Method { get; set; }
    public string? Notes { get; set; }
}
