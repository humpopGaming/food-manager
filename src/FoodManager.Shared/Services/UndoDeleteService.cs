using FoodManager.Shared.Models;

namespace FoodManager.Shared.Services;

public sealed class UndoDeleteService
{
    public ShoppingItem? PendingItem { get; private set; }

    public void Stage(ShoppingItem item) => PendingItem = item;

    public void Commit() => PendingItem = null;

    public ShoppingItem? Undo()
    {
        var item = PendingItem;
        PendingItem = null;
        return item;
    }
}
