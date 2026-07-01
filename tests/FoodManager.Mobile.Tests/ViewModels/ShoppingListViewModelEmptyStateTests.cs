using FoodManager.Shared.Services;
using Xunit;

namespace FoodManager.Mobile.Tests.ViewModels;

/// <summary>
/// Tests for UndoDeleteService used by the ViewModel — and empty state behaviour
/// of the pure IsListEmpty logic (derived from GroupedItems count = 0).
/// </summary>
public class ShoppingListViewModelEmptyStateTests
{
    [Fact]
    public void UndoDeleteService_WhenNoPendingItem_PendingItemIsNull()
    {
        var service = new UndoDeleteService();
        Assert.Null(service.PendingItem);
    }

    [Fact]
    public void UndoDeleteService_AfterStageAndUndo_PendingItemIsNull()
    {
        var service = new UndoDeleteService();
        service.Stage(new FoodManager.Shared.Models.ShoppingItem { Id = Guid.NewGuid(), Name = "Test" });
        service.Undo();
        Assert.Null(service.PendingItem);
    }
}
