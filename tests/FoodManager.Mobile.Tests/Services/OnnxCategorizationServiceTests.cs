using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using Moq;
using Xunit;

namespace FoodManager.Mobile.Tests.Services;

public class OnnxCategorizationServiceTests
{
    private static readonly Guid DairyId = Guid.NewGuid();
    private static readonly Guid BakeryId = Guid.NewGuid();
    private static readonly Guid UncategorizedId = Guid.NewGuid();

    private static List<Category> MakeCategories() =>
    [
        new() { Id = DairyId,         Name = "Dairy",         DisplayOrder = 0 },
        new() { Id = BakeryId,        Name = "Bakery",        DisplayOrder = 1 },
        new() { Id = UncategorizedId, Name = "Uncategorized", DisplayOrder = 9, IsSystemDefault = true },
    ];

    [Fact]
    public async Task SuggestCategoryAsync_ItemClosestToDairy_ReturnsDairyId()
    {
        var mockEmbedder = new Mock<IEmbedder>();
        mockEmbedder.Setup(e => e.EmbedAsync("Dairy")).ReturnsAsync([1f, 0f, 0f]);
        mockEmbedder.Setup(e => e.EmbedAsync("Bakery")).ReturnsAsync([0f, 1f, 0f]);
        mockEmbedder.Setup(e => e.EmbedAsync("Uncategorized")).ReturnsAsync([0f, 0f, 1f]);
        mockEmbedder.Setup(e => e.EmbedAsync("Milk")).ReturnsAsync([0.99f, 0.01f, 0f]);

        var service = new EmbeddingCategorizationService(mockEmbedder.Object, UncategorizedId);

        var result = await service.SuggestCategoryAsync("Milk", MakeCategories());

        Assert.Equal(DairyId, result);
    }

    [Fact]
    public async Task SuggestCategoryAsync_LowConfidenceItem_ReturnsUncategorizedId()
    {
        // Use 3D space: Dairy=[1,0,0], Bakery=[0,1,0].
        // Uncategorized is excluded from scoring (it is the fallback).
        // Unknown item = [0,0,1] → cosine with Dairy=0, Bakery=0 → both below threshold → Uncategorized.
        var mockEmbedder = new Mock<IEmbedder>();
        mockEmbedder.Setup(e => e.EmbedAsync("Dairy")).ReturnsAsync([1f, 0f, 0f]);
        mockEmbedder.Setup(e => e.EmbedAsync("Bakery")).ReturnsAsync([0f, 1f, 0f]);
        mockEmbedder.Setup(e => e.EmbedAsync("xyzzy_unknown_item_abc"))
            .ReturnsAsync([0f, 0f, 1f]);

        var service = new EmbeddingCategorizationService(mockEmbedder.Object, UncategorizedId);

        var result = await service.SuggestCategoryAsync("xyzzy_unknown_item_abc", MakeCategories());

        Assert.Equal(UncategorizedId, result);
    }

    [Fact]
    public async Task SuggestCategoryAsync_EmptyItemName_ReturnsUncategorizedId()
    {
        var mockEmbedder = new Mock<IEmbedder>();
        var service = new EmbeddingCategorizationService(mockEmbedder.Object, UncategorizedId);

        var result = await service.SuggestCategoryAsync("   ", MakeCategories());

        Assert.Equal(UncategorizedId, result);
        mockEmbedder.Verify(e => e.EmbedAsync(It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task SuggestCategoryAsync_CategoryListChanges_RebuildsCategoryEmbeddings()
    {
        var mockEmbedder = new Mock<IEmbedder>();
        mockEmbedder.Setup(e => e.EmbedAsync(It.IsAny<string>())).ReturnsAsync([1f, 0f, 0f]);

        var service = new EmbeddingCategorizationService(mockEmbedder.Object, UncategorizedId);
        var categoriesV1 = MakeCategories();
        await service.SuggestCategoryAsync("Milk", categoriesV1);

        var produceId = Guid.NewGuid();
        var categoriesV2 = new List<Category>(categoriesV1)
        {
            new() { Id = produceId, Name = "Produce", DisplayOrder = 10 }
        };

        await service.SuggestCategoryAsync("Milk", categoriesV2);

        mockEmbedder.Verify(e => e.EmbedAsync("Produce"), Times.Once);
    }
}
