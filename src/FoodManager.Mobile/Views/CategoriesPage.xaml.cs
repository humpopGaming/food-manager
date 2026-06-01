using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class CategoriesPage : ContentPage
{
    public CategoriesPage(CategoriesViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is CategoriesViewModel vm)
            vm.LoadCommand.Execute(null);
    }
}
