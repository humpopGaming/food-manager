using System.Text.Json;

namespace FoodManager.Mobile.Services;

public class MockAiCategorizationService : IAiCategorizationService
{
    private record CategoryRule(string[] Keywords, string Category);
    private record RulesFile(CategoryRule[] Rules);

    private List<CategoryRule>? _rules;

    public async Task<string> SuggestCategoryAsync(string itemName)
    {
        if (string.IsNullOrWhiteSpace(itemName))
            return "Uncategorized";

        _rules ??= await LoadRulesAsync();

        var lower = itemName.Trim().ToLowerInvariant();

        // Longest-match: prefer the most specific (longest) keyword to avoid
        // substring conflicts, e.g. "toilet roll" beats "roll"
        string bestCategory = "Uncategorized";
        int bestLength = 0;

        foreach (var rule in _rules)
        {
            foreach (var k in rule.Keywords)
            {
                if (lower.Contains(k) && k.Length > bestLength)
                {
                    bestCategory = rule.Category;
                    bestLength = k.Length;
                }
            }
        }

        return bestCategory;
    }

    private static async Task<List<CategoryRule>> LoadRulesAsync()
    {
        using var stream = await FileSystem.OpenAppPackageFileAsync("category-rules.json");
        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync();
        var options = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var file = JsonSerializer.Deserialize<RulesFile>(json, options);
        return file?.Rules.ToList() ?? new List<CategoryRule>();
    }
}
