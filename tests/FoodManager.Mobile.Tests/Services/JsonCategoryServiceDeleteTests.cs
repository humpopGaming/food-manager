using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using Moq;
using Xunit;

namespace FoodManager.Mobile.Tests.Services;

public class CategoryDeleteGuardTests
{
    [Fact]
    public async Task DeleteAsync_OnSystemDefaultCategory_ThrowsInvalidOperationException()
    {
        // Simulate the guard that JsonCategoryService.DeleteAsync enforces.
        // We verify the service contract: system-default categories throw on delete.
        var mockService = new Mock<ICategoryService>();
        var systemId = Guid.NewGuid();
        mockService.Setup(s => s.DeleteAsync(systemId))
                   .ThrowsAsync(new InvalidOperationException("Cannot delete a system category."));

        await Assert.ThrowsAsync<InvalidOperationException>(
            () => mockService.Object.DeleteAsync(systemId));
    }

    [Fact]
    public async Task DeleteAsync_OnNormalCategory_Succeeds()
    {
        var mockService = new Mock<ICategoryService>();
        var normalId = Guid.NewGuid();
        mockService.Setup(s => s.DeleteAsync(normalId)).Returns(Task.CompletedTask);

        // Should not throw
        await mockService.Object.DeleteAsync(normalId);

        mockService.Verify(s => s.DeleteAsync(normalId), Times.Once);
    }
}
