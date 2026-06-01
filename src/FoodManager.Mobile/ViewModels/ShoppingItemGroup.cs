using FoodManager.Shared.Models;

namespace FoodManager.Mobile.ViewModels;

/// <summary>
/// Groups shopping items under a named category heading for CollectionView grouping.
/// </summary>
public sealed class ShoppingItemGroup : List<ShoppingItem>
{
    public string CategoryName { get; }
    public int DisplayOrder { get; }
    public int ItemCount => Count;

    public ShoppingItemGroup(Category category, IEnumerable<ShoppingItem> items)
        : base(items)
    {
        CategoryName = category.Name;
        DisplayOrder = category.DisplayOrder;
    }
}
