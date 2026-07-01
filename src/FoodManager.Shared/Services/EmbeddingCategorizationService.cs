using FoodManager.Shared.Models;

namespace FoodManager.Shared.Services;

public class EmbeddingCategorizationService : IAiCategorizationService
{
    private const float ConfidenceThreshold = 0.35f;

    private readonly IEmbedder _embedder;
    private readonly Guid _uncategorizedId;

    private Dictionary<Guid, float[]> _categoryEmbeddings = [];
    private HashSet<Guid> _cachedCategoryIds = [];

    public EmbeddingCategorizationService(IEmbedder embedder, Guid uncategorizedId)
    {
        _embedder = embedder;
        _uncategorizedId = uncategorizedId;
    }

    public async Task<Guid> SuggestCategoryAsync(string itemName, IReadOnlyList<Category> categories)
    {
        if (string.IsNullOrWhiteSpace(itemName))
            return _uncategorizedId;

        await EnsureCategoryEmbeddingsAsync(categories);

        var itemEmbedding = await _embedder.EmbedAsync(itemName.Trim());
        if (itemEmbedding.Length == 0)
            return _uncategorizedId;

        itemEmbedding = Normalise(itemEmbedding);

        var bestId = _uncategorizedId;
        var bestScore = ConfidenceThreshold;

        foreach (var (id, categoryVector) in _categoryEmbeddings)
        {
            var score = Dot(itemEmbedding, categoryVector);
            if (score > bestScore)
            {
                bestScore = score;
                bestId = id;
            }
        }

        return bestId;
    }

    private async Task EnsureCategoryEmbeddingsAsync(IReadOnlyList<Category> categories)
    {
        // Exclude Uncategorized from embedding comparison — it is a fallback, not a candidate.
        var scoreable = categories.Where(c => c.Id != _uncategorizedId).ToList();
        var incomingIds = scoreable.Select(c => c.Id).ToHashSet();
        if (incomingIds.SetEquals(_cachedCategoryIds))
            return;

        var newEmbeddings = new Dictionary<Guid, float[]>();
        foreach (var category in scoreable)
        {
            var embedding = await _embedder.EmbedAsync(category.Name.Replace("&", "and"));
            if (embedding.Length == 0) return; // model unavailable — skip caching
            newEmbeddings[category.Id] = Normalise(embedding);
        }

        _categoryEmbeddings = newEmbeddings;
        _cachedCategoryIds = incomingIds;
    }

    private static float[] Normalise(float[] v)
    {
        var magnitude = MathF.Sqrt(v.Sum(x => x * x));
        if (magnitude < 1e-8f) return v;
        return v.Select(x => x / magnitude).ToArray();
    }

    private static float Dot(float[] a, float[] b)
    {
        var sum = 0f;
        var len = Math.Min(a.Length, b.Length);
        for (var i = 0; i < len; i++) sum += a[i] * b[i];
        return sum;
    }
}
