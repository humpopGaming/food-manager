using System.Text.Json;

namespace FoodManager.Api.Services;

public class MockAiCategorizationService : IAiCategorizationService
{
    private record CategoryRule(string[] Keywords, string Category);
    private record RulesFile(CategoryRule[] Rules);

    private readonly List<CategoryRule> _rules;

    public MockAiCategorizationService()
    {
        _rules = LoadRules();
    }

    public Task<string> SuggestCategoryAsync(string itemName)
    {
        if (string.IsNullOrWhiteSpace(itemName))
            return Task.FromResult("Uncategorized");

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

        return Task.FromResult(bestCategory);
    }

    private static List<CategoryRule> LoadRules()
    {
        var path = Path.Combine(AppContext.BaseDirectory, "Data", "seed", "category-rules.json");

        if (!File.Exists(path))
            return new List<CategoryRule>();

        var json = File.ReadAllText(path);
        var options = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var file = JsonSerializer.Deserialize<RulesFile>(json, options);
        return file?.Rules.ToList() ?? new List<CategoryRule>();
    }
}
