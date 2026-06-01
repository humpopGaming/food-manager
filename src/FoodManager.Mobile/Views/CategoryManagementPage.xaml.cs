using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class CategoryManagementPage : ContentPage
{
    public CategoryManagementPage(CategoryManagementViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is CategoryManagementViewModel vm)
            vm.LoadCommand.Execute(null);
    }
}
