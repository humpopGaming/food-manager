namespace FoodManager.Shared.Services;

public interface IEmbedder
{
    Task<float[]> EmbedAsync(string text);
}
