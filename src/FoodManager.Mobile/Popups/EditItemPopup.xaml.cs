using CommunityToolkit.Maui.Views;
using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Popups;

public partial class EditItemPopup : Popup
{
    private double _panStartY;

    public EditItemPopup(EditItemPopupViewModel vm, ShoppingItem item)
    {
        InitializeComponent();
        BindingContext = vm;
        vm.Load(item);
        vm.Done += async (_, _) => await CloseAsync();
    }

    private async void OnHandlePanUpdated(object? sender, PanUpdatedEventArgs e)
    {
        switch (e.StatusType)
        {
            case GestureStatus.Running:
                _panStartY = e.TotalY;
                break;
            case GestureStatus.Completed:
                if (_panStartY > 60)
                    await CloseAsync();
                break;
        }
    }
}
