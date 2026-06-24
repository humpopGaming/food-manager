using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class CategoryManagementPage : ContentPage
{
    public CategoryManagementPage(CategoryManagementViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;

        vm.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(CategoryManagementViewModel.IsAddingCategory) &&
                vm.IsAddingCategory)
            {
                Dispatcher.Dispatch(() => AddCategoryEntry.Focus());
            }
        };

        AddCategoryEntry.Unfocused += (_, _) =>
        {
            if (BindingContext is CategoryManagementViewModel cvm)
                cvm.CancelAddCategoryCommand.Execute(null);
        };
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is CategoryManagementViewModel vm)
            vm.LoadCommand.Execute(null);
    }
}
