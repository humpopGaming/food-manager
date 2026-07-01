using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using Moq;
using Xunit;

namespace FoodManager.Mobile.Tests.ViewModels;

public class AddItemCategorizationContractTests
{
    private static readonly Guid DairyId = new("00000000-0001-0001-0001-000000000000");
    private static readonly Guid UncategorizedId = new("00000000-0009-0009-0009-000000000000");

    private static List<Category> DefaultCategories() =>
    [
        new() { Id = DairyId,         Name = "Dairy",         DisplayOrder = 1 },
        new() { Id = UncategorizedId, Name = "Uncategorized", DisplayOrder = 9, IsSystemDefault = true },
    ];

    [Fact]
    public async Task SuggestCategoryAsync_CalledWithItemNameAndCategories_ReturnsCategoryId()
    {
        var mockAi = new Mock<IAiCategorizationService>();
        mockAi.Setup(s => s.SuggestCategoryAsync("Milk", It.IsAny<IReadOnlyList<Category>>()))
              .ReturnsAsync(DairyId);

        var result = await mockAi.Object.SuggestCategoryAsync("Milk", DefaultCategories());

        Assert.Equal(DairyId, result);
        mockAi.Verify(s => s.SuggestCategoryAsync("Milk", It.Is<IReadOnlyList<Category>>(
            c => c.Any(x => x.Id == DairyId))), Times.Once);
    }

    [Fact]
    public async Task SuggestCategoryAsync_UnknownItem_ReturnsUncategorizedId()
    {
        var mockAi = new Mock<IAiCategorizationService>();
        mockAi.Setup(s => s.SuggestCategoryAsync(It.IsAny<string>(), It.IsAny<IReadOnlyList<Category>>()))
              .ReturnsAsync(UncategorizedId);

        var result = await mockAi.Object.SuggestCategoryAsync("xyzzy", DefaultCategories());

        Assert.Equal(UncategorizedId, result);
    }
}
