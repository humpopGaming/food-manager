using System.Text.Json;
using FoodManager.Shared.Models;
using FoodManager.Shared.Services;

namespace FoodManager.Mobile.Services;

public class MockAiCategorizationService : IAiCategorizationService
{
    private record CategoryRule(string[] Keywords, string Category);
    private record RulesFile(CategoryRule[] Rules);

    private static readonly Guid UncategorizedId = new("00000000-0009-0009-0009-000000000000");

    private List<CategoryRule>? _rules;

    public async Task<Guid> SuggestCategoryAsync(string itemName, IReadOnlyList<Category> categories)
    {
        if (string.IsNullOrWhiteSpace(itemName))
            return UncategorizedId;

        _rules ??= await LoadRulesAsync();

        var lower = itemName.Trim().ToLowerInvariant();
        string bestCategoryName = string.Empty;
        int bestLength = 0;

        foreach (var rule in _rules)
        {
            foreach (var k in rule.Keywords)
            {
                if (lower.Contains(k) && k.Length > bestLength)
                {
                    bestCategoryName = rule.Category;
                    bestLength = k.Length;
                }
            }
        }

        if (string.IsNullOrEmpty(bestCategoryName))
            return UncategorizedId;

        var match = categories.FirstOrDefault(c =>
            string.Equals(c.Name, bestCategoryName, StringComparison.OrdinalIgnoreCase));

        return match?.Id ?? UncategorizedId;
    }

    private static async Task<List<CategoryRule>> LoadRulesAsync()
    {
        using var stream = await FileSystem.OpenAppPackageFileAsync("category-rules.json");
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var options = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var file = JsonSerializer.Deserialize<RulesFile>(json, options);
        return file?.Rules.ToList() ?? [];
    }
}
