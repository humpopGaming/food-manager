namespace FoodManager.Mobile.Services;

/// <summary>
/// Thrown by <see cref="JsonShoppingListService.AddAsync"/> when an item
/// with the same name (case-insensitive) already exists in the list.
/// </summary>
public sealed class DuplicateItemException : Exception
{
    public string ItemName { get; }

    public DuplicateItemException(string itemName)
        : base($"An item named '{itemName}' already exists in the shopping list.")
    {
        ItemName = itemName;
    }
}
