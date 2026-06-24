using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class ShoppingListPage : ContentPage
{
    public ShoppingListPage(ShoppingListViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;

        vm.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(ShoppingListViewModel.IsAddingItem) &&
                vm.IsAddingItem)
            {
                // Auto-focus the entry when it becomes visible
                Dispatcher.Dispatch(() => AddItemEntry.Focus());
            }
        };

        AddItemEntry.Unfocused += (_, _) =>
        {
            if (BindingContext is ShoppingListViewModel svm)
                svm.CancelAddItemCommand.Execute(null);
        };
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is ShoppingListViewModel vm)
            vm.LoadCommand.Execute(null);
    }
}
