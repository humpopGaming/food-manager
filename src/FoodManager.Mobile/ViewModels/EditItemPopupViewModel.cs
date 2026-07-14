using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.ViewModels;

public partial class EditItemPopupViewModel : ObservableObject
{
    [ObservableProperty] private string _name = string.Empty;
    [ObservableProperty] private decimal? _quantity;
    [ObservableProperty] private string? _unit;
    [ObservableProperty] private string? _note;

    public Guid ItemId { get; private set; }
    public bool IsSaved { get; private set; }

    public event EventHandler? Done;

    public void Load(ShoppingItem item)
    {
        ItemId = item.Id;
        Name = item.Name;
        Quantity = item.Quantity;
        Unit = item.Unit;
        Note = item.Note;
    }

    [RelayCommand]
    private void Increment() => Quantity = (Quantity ?? 0) + 1;

    [RelayCommand]
    private void Decrement() => Quantity = Math.Max(0, (Quantity ?? 0) - 1);

    [RelayCommand]
    private void SelectUnit(string unit) => Unit = unit;

    [RelayCommand]
    private void CommitDone()
    {
        IsSaved = true;
        Done?.Invoke(this, EventArgs.Empty);
    }

    public ShoppingItem BuildResult() => new()
    {
        Id = ItemId,
        Name = Name.Trim(),
        Quantity = Quantity,
        Unit = Unit,
        Note = Note
    };
}
