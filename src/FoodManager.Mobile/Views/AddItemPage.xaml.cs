using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class AddItemPage : ContentPage
{
    public AddItemPage(AddItemViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is AddItemViewModel vm)
            vm.LoadCategoriesCommand.Execute(null);
    }
}
