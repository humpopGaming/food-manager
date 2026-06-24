using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile.Views;

public partial class SettingDetailPage : ContentPage
{
    public SettingDetailPage(SettingDetailViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }
}
