using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using Moq;
using Xunit;

namespace FoodManager.Mobile.Tests.ViewModels;

/// <summary>
/// Tests for the UndoDeleteService — the pure logic extracted from the ViewModel
/// that manages the undo window for swipe-delete.
/// </summary>
public class UndoDeleteServiceTests
{
    [Fact]
    public void Stage_StoresPendingItem()
    {
        var service = new UndoDeleteService();
        var item = new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk" };

        service.Stage(item);

        Assert.Equal(item, service.PendingItem);
    }

    [Fact]
    public void Commit_ClearsPendingItem()
    {
        var service = new UndoDeleteService();
        service.Stage(new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk" });

        service.Commit();

        Assert.Null(service.PendingItem);
    }

    [Fact]
    public void Undo_ReturnsPendingItemAndClears()
    {
        var service = new UndoDeleteService();
        var item = new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk" };
        service.Stage(item);

        var restored = service.Undo();

        Assert.Equal(item, restored);
        Assert.Null(service.PendingItem);
    }

    [Fact]
    public void Undo_WhenNoPendingItem_ReturnsNull()
    {
        var service = new UndoDeleteService();

        var restored = service.Undo();

        Assert.Null(restored);
    }
}
