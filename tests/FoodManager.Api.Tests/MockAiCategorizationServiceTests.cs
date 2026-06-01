using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class MockAiCategorizationServiceTests
{
    private readonly MockAiCategorizationService _sut;

    public MockAiCategorizationServiceTests()
    {
        _sut = new MockAiCategorizationService();
    }

    [Theory]
    [InlineData("milk", "Dairy")]
    [InlineData("Milk", "Dairy")]
    [InlineData("MILK", "Dairy")]
    [InlineData("cheddar", "Dairy")]
    [InlineData("bread", "Bakery")]
    [InlineData("sourdough", "Bakery")]
    [InlineData("red pepper", "Produce")]
    [InlineData("apple", "Produce")]
    [InlineData("chicken", "Meat & Fish")]
    [InlineData("salmon", "Meat & Fish")]
    [InlineData("baked beans", "Tinned & Jarred")]
    [InlineData("frozen peas", "Frozen")]
    [InlineData("orange juice", "Drinks")]
    [InlineData("crisps", "Snacks")]
    [InlineData("toilet roll", "Household")]
    public async Task SuggestCategoryAsync_KnownItem_ReturnsCorrectCategory(string itemName, string expectedCategory)
    {
        var result = await _sut.SuggestCategoryAsync(itemName);
        Assert.Equal(expectedCategory, result);
    }

    [Theory]
    [InlineData("xylophone parts")]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("randomthingXYZ")]
    public async Task SuggestCategoryAsync_UnknownItem_ReturnsUncategorized(string itemName)
    {
        var result = await _sut.SuggestCategoryAsync(itemName);
        Assert.Equal("Uncategorized", result);
    }
}
