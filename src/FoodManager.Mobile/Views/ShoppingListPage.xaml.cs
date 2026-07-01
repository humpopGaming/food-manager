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

    protected override async void OnDisappearing()
    {
        base.OnDisappearing();
        if (BindingContext is ShoppingListViewModel vm)
            await vm.CommitPendingUndoAsync();
    }

    private async void OnItemDragStarting(object sender, DragStartingEventArgs e)
    {
        // Android requires non-empty ClipData or it silently rejects the drop
        if (BindingContext is ShoppingListViewModel vm && vm.DraggedItem is not null)
            e.Data.Text = vm.DraggedItem.Id.ToString();

        if (sender is GestureRecognizer gr && gr.Parent is VisualElement view)
            await view.ScaleToAsync(1.06, 120, Easing.CubicOut);
    }

    private async void OnItemDropCompleted(object sender, DropCompletedEventArgs e)
    {
        if (sender is GestureRecognizer gr && gr.Parent is VisualElement view)
            await view.ScaleToAsync(1.0, 100, Easing.CubicIn);
    }
}
