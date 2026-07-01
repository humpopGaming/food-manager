using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.Views;

public partial class ShoppingListPage : ContentPage
{
    private const uint SwipeOffDuration = 200;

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

    private async void OnSwipeItemInvoked(object sender, EventArgs e)
    {
        // Navigate from SwipeItem → SwipeItems → SwipeView
        if (sender is not SwipeItem swipeItem) return;
        if (swipeItem.Parent is not SwipeItems swipeItems) return;
        if (swipeItems.Parent is not SwipeView swipeView) return;

        // Animate the entire SwipeView (not just its content) so the action background
        // travels with the card instead of staying visible while the card slides away
        bool swipedLeft = swipeView.RightItems?.OfType<SwipeItem>().Contains(swipeItem) == true;
        double screenWidth = DeviceDisplay.MainDisplayInfo.Width / DeviceDisplay.MainDisplayInfo.Density;
        double target = swipedLeft ? -screenWidth : screenWidth;

        await swipeView.TranslateToAsync(target, 0, SwipeOffDuration, Easing.CubicIn);

        if (swipeView.BindingContext is ShoppingItem item && BindingContext is ShoppingListViewModel vm)
            // Fire without awaiting: DeleteItemAsync removes the item from the collection
            // synchronously (before its first await), so the list updates in the same frame.
            // The I/O runs in the background without blocking the UI thread.
            _ = vm.DeleteItemCommand.ExecuteAsync(item);

        // Reset translation on the (now recycled) view so it doesn't affect the next item
        swipeView.TranslationX = 0;
    }

    private async void OnItemDragStarting(object sender, DragStartingEventArgs e)
    {
        // Android requires non-empty ClipData or it silently rejects the drop
        if (BindingContext is ShoppingListViewModel vm && vm.DraggedItem is not null)
            e.Data.Text = vm.DraggedItem.Id.ToString();

        if (sender is GestureRecognizer gr && gr.Parent is VisualElement dragView)
            await dragView.ScaleToAsync(1.06, 120, Easing.CubicOut);
    }

    private async void OnItemDropCompleted(object sender, DropCompletedEventArgs e)
    {
        if (sender is GestureRecognizer gr && gr.Parent is VisualElement dragView)
            await dragView.ScaleToAsync(1.0, 100, Easing.CubicIn);
    }
}
