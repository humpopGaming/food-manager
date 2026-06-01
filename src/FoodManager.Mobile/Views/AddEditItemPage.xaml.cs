using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class AddEditItemPage : ContentPage
{
    public AddEditItemPage(AddEditItemViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        if (BindingContext is AddEditItemViewModel vm)
            vm.LoadCategoriesCommand.Execute(null);
    }
}
