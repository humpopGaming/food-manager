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

    // Route CheckBox changes through the ViewModel's TogglePurchased command
    private void OnCheckBoxCheckedChanged(object sender, CheckedChangedEventArgs e)
    {
        if (sender is CheckBox { BindingContext: ShoppingItem item } &&
            BindingContext is ShoppingListViewModel vm)
        {
            vm.TogglePurchasedCommand.Execute(item);
        }
    }
}

