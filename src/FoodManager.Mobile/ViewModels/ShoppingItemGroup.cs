using System.ComponentModel;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.ViewModels;

public sealed class ShoppingItemGroup : List<ShoppingItem>, INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    private bool _isHoverTarget;
    public bool IsHoverTarget
    {
        get => _isHoverTarget;
        set
        {
            if (_isHoverTarget == value) return;
            _isHoverTarget = value;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(IsHoverTarget)));
        }
    }

    public Category Category { get; }
    public string CategoryName { get; }
    public int DisplayOrder { get; }
    public int ItemCount => Count;

    public ShoppingItemGroup(Category category, IEnumerable<ShoppingItem> items)
        : base(items)
    {
        Category = category;
        CategoryName = category.Name;
        DisplayOrder = category.DisplayOrder;
    }
}
