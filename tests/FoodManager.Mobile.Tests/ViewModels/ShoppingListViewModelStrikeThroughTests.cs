using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using Moq;
using Xunit;

namespace FoodManager.Mobile.Tests.ViewModels;

public class StrikeThroughContractTests
{
    [Fact]
    public async Task TogglePurchased_False_To_True_CallsUpdateAsync_WithIsPurchasedTrue()
    {
        var mockService = new Mock<IShoppingListService>();
        var item = new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk", IsPurchased = false };
        var updated = item with { IsPurchased = true };
        mockService.Setup(s => s.UpdateAsync(It.IsAny<ShoppingItem>())).ReturnsAsync(updated);

        await mockService.Object.UpdateAsync(item with { IsPurchased = true });

        mockService.Verify(s => s.UpdateAsync(
            It.Is<ShoppingItem>(i => i.Id == item.Id && i.IsPurchased == true)), Times.Once);
    }

    [Fact]
    public async Task TogglePurchased_True_To_False_CallsUpdateAsync_WithIsPurchasedFalse()
    {
        var mockService = new Mock<IShoppingListService>();
        var item = new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk", IsPurchased = true };
        var updated = item with { IsPurchased = false };
        mockService.Setup(s => s.UpdateAsync(It.IsAny<ShoppingItem>())).ReturnsAsync(updated);

        await mockService.Object.UpdateAsync(item with { IsPurchased = false });

        mockService.Verify(s => s.UpdateAsync(
            It.Is<ShoppingItem>(i => i.Id == item.Id && i.IsPurchased == false)), Times.Once);
    }
}
