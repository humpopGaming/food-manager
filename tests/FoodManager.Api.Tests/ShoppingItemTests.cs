using Xunit;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Tests;

public class ShoppingItemTests
{
    [Theory]
    [InlineData("milk", "Milk")]
    [InlineData("  milk ", "Milk")]
    [InlineData("Milk", "Milk")]
    [InlineData("oat milk", "Oat milk")]
    [InlineData("tOMATOES", "TOMATOES")]
    [InlineData("", "")]
    public void Name_CapitalisesFirstLetterOnly(string input, string expected)
    {
        Assert.Equal(expected, new ShoppingItem { Name = input }.Name);
    }

    [Fact]
    public void Name_StaysCapitalisedWhenCopiedWithWith()
    {
        var item = new ShoppingItem { Name = "Milk" } with { Name = "bread" };
        Assert.Equal("Bread", item.Name);
    }
}
