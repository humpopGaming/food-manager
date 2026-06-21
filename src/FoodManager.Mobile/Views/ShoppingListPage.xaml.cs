using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Views;

public partial class ShoppingListPage : ContentPage
{
    public ShoppingListPage(ShoppingListViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is ShoppingListViewModel vm)
            vm.LoadCommand.Execute(null);
    }

    // Route CheckBox changes through the ViewModel's TogglePurchased command.
    // Guard: skip when the binding system re-sets IsChecked after RebuildGroups
    // (e.Value == item.IsPurchased means it's a sync from model, not a user tap).
    private void OnCheckBoxCheckedChanged(object sender, CheckedChangedEventArgs e)
    {
        if (sender is CheckBox { BindingContext: ShoppingItem item } &&
            BindingContext is ShoppingListViewModel vm &&
            e.Value != item.IsPurchased)
        {
            vm.TogglePurchasedCommand.Execute(item);
        }
    }
}

