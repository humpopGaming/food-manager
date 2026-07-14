using CommunityToolkit.Maui.Extensions;
using FoodManager.Mobile.Popups;
using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Models;
using Microsoft.Extensions.DependencyInjection;

namespace FoodManager.Mobile.Views;

public partial class ShoppingListPage : ContentPage
{
    private const uint SwipeOffDuration = 200;
    private const int DoubleTapWindowMs = 260;

    private readonly IServiceProvider _serviceProvider;
    private readonly Dictionary<Guid, CancellationTokenSource> _pendingSingleTaps = [];

    public ShoppingListPage(ShoppingListViewModel vm, IServiceProvider serviceProvider)
    {
        InitializeComponent();
        BindingContext = vm;
        _serviceProvider = serviceProvider;
        vm.PropertyChanged += OnViewModelPropertyChanged;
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
        {
            await vm.CommitPendingUndoAsync();
            vm.StopAutoDeleteSweep();
        }
    }

    private void OnViewModelPropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName != nameof(ShoppingListViewModel.ProgressFraction)) return;
        if (sender is not ShoppingListViewModel vm) return;

        var start = ProgressFillBox.ScaleX;
        var target = vm.ProgressFraction;
        if (Math.Abs(target - start) < 0.001) return;

        ProgressFillBox.Animate("ProgressBarAnimation", v => ProgressFillBox.ScaleX = v,
            start, target, length: 350, easing: Easing.CubicOut);
    }

    // ── Single vs double tap disambiguation ─────────────────────────────────
    // MAUI doesn't suppress the single-tap recognizer when a double-tap also fires,
    // so a single tap is deferred briefly to see whether a double tap follows it.

    private async void OnNameSingleTapped(object sender, TappedEventArgs e)
    {
        if (sender is not Element { BindingContext: ShoppingItem item }) return;
        if (BindingContext is not ShoppingListViewModel vm) return;

        _pendingSingleTaps.TryGetValue(item.Id, out var existingCts);
        existingCts?.Cancel();

        var cts = new CancellationTokenSource();
        _pendingSingleTaps[item.Id] = cts;
        var token = cts.Token;

        try
        {
            await Task.Delay(DoubleTapWindowMs, token);
        }
        catch (TaskCanceledException)
        {
            return; // superseded by a double tap
        }

        _pendingSingleTaps.Remove(item.Id);
        await vm.ToggleStruckCommand.ExecuteAsync(item);
    }

    private async void OnNameDoubleTapped(object sender, TappedEventArgs e)
    {
        if (sender is not Element { BindingContext: ShoppingItem item }) return;

        if (_pendingSingleTaps.TryGetValue(item.Id, out var cts))
        {
            cts.Cancel();
            _pendingSingleTaps.Remove(item.Id);
        }

        var vm = _serviceProvider.GetRequiredService<EditItemPopupViewModel>();
        var popup = new EditItemPopup(vm, item);
        await this.ShowPopupAsync(popup);

        if (vm.IsSaved && BindingContext is ShoppingListViewModel listVm)
            await listVm.SaveItemDetailsAsync(vm.BuildResult());
    }

    private async void OnSwipeItemInvoked(object sender, EventArgs e)
    {
        // Navigate from SwipeItem → SwipeItems → SwipeView
        if (sender is not SwipeItem swipeItem) return;
        if (swipeItem.Parent is not SwipeItems swipeItems) return;
        if (swipeItems.Parent is not SwipeView swipeView) return;

        bool swipedLeft = swipeView.RightItems?.OfType<SwipeItem>().Contains(swipeItem) == true;
        double screenWidth = DeviceDisplay.MainDisplayInfo.Width / DeviceDisplay.MainDisplayInfo.Density;
        double target = swipedLeft ? -screenWidth : screenWidth;

        await swipeView.TranslateToAsync(target, 0, SwipeOffDuration, Easing.CubicIn);

        if (swipeView.BindingContext is ShoppingItem item && BindingContext is ShoppingListViewModel vm)
        {
            if (swipedLeft)
                // Fire without awaiting: DeleteItemAsync removes the item from the collection
                // synchronously (before its first await), so the list updates in the same frame.
                _ = vm.DeleteItemCommand.ExecuteAsync(item);
            else
                _ = vm.TogglePurchasedCommand.ExecuteAsync(item);
        }

        // Reset translation on the (now recycled) view so it doesn't affect the next item
        swipeView.TranslationX = 0;
    }

    // ── Drag-to-reorder (grip handle) ───────────────────────────────────────
    // Pan-driven rather than the platform's native DragGestureRecognizer/
    // DropGestureRecognizer: the row follows the finger 1:1 and eases into its
    // slot on release, instead of a detached OS drag ghost with an abrupt drop.
    // NOTE: this only supports dropping onto another item's row (which recategorizes
    // to that item's category, same as before) — dropping directly onto an empty
    // category's header band isn't wired up in this pass.

    private VisualElement? _draggedRow;
    private const double EstimatedRowHeight = 70;

    private void OnGripPanUpdated(object? sender, PanUpdatedEventArgs e)
    {
        System.Diagnostics.Debug.WriteLine($"[DragDebug] OnGripPanUpdated fired: {e.StatusType}, TotalY={e.TotalY}");

        if (sender is not Label grip)
        {
            System.Diagnostics.Debug.WriteLine($"[DragDebug] abort: sender is {sender?.GetType().Name ?? "null"}, not Label");
            return;
        }
        if (grip.Parent is not Grid contentGrid)
        {
            System.Diagnostics.Debug.WriteLine($"[DragDebug] abort: grip.Parent is {grip.Parent?.GetType().Name ?? "null"}, not Grid");
            return;
        }
        if (contentGrid.Parent is not Grid rowGrid)
        {
            System.Diagnostics.Debug.WriteLine($"[DragDebug] abort: contentGrid.Parent is {contentGrid.Parent?.GetType().Name ?? "null"}, not Grid");
            return;
        }
        if (grip.BindingContext is not ShoppingItem item)
        {
            System.Diagnostics.Debug.WriteLine("[DragDebug] abort: grip.BindingContext is not ShoppingItem");
            return;
        }
        if (BindingContext is not ShoppingListViewModel vm)
        {
            System.Diagnostics.Debug.WriteLine("[DragDebug] abort: page BindingContext is not ShoppingListViewModel");
            return;
        }

        switch (e.StatusType)
        {
            case GestureStatus.Started:
                System.Diagnostics.Debug.WriteLine($"[DragDebug] Started drag on '{item.Name}'");
                _draggedRow = rowGrid;
                rowGrid.ZIndex = 100;
                vm.StartDragCommand.Execute(item);
                _ = rowGrid.ScaleToAsync(1.03, 100, Easing.CubicOut);
                break;

            case GestureStatus.Running:
                if (_draggedRow is null)
                {
                    System.Diagnostics.Debug.WriteLine("[DragDebug] Running but _draggedRow is null");
                    return;
                }
                _draggedRow.TranslationY = e.TotalY;

                var rowHeight = _draggedRow.Height > 0 ? _draggedRow.Height : EstimatedRowHeight;
                var hoverItem = ResolveDragTarget(vm, item, e.TotalY, rowHeight);
                System.Diagnostics.Debug.WriteLine($"[DragDebug] Running: TranslationY set to {e.TotalY}, rowHeight={rowHeight}, hoverItem={hoverItem?.Name}");
                if (hoverItem is not null)
                    vm.DragOverItemCommand.Execute(hoverItem);
                break;

            case GestureStatus.Completed:
            case GestureStatus.Canceled:
                System.Diagnostics.Debug.WriteLine($"[DragDebug] {e.StatusType}");
                _ = CommitPanDragAsync(vm);
                break;
        }
    }

    // Category headers take up real vertical space between groups, but the naive
    // "TotalY / rowHeight = steps into a flat item list" approach ignored that
    // entirely, so the resolved target drifted the moment a drag crossed a category
    // boundary — explaining why cross-category dragging felt broken. This instead
    // builds a virtual Y-position for every item (header height + item heights,
    // walked in the same order the list actually renders), places the dragged
    // item's original slot within that same space, and picks whichever item's slot
    // is now closest to the dragged item's current (original + TotalY) position —
    // correct regardless of how many category headers sit in between.
    private const double EstimatedHeaderHeight = 46;

    private static ShoppingItem? ResolveDragTarget(ShoppingListViewModel vm, ShoppingItem draggedItem, double totalY, double rowHeight)
    {
        var positions = new List<(ShoppingItem Item, double Top)>();
        double cumulative = 0;
        double draggedOriginalY = -1;

        foreach (var group in vm.GroupedItems)
        {
            cumulative += EstimatedHeaderHeight;
            foreach (var listItem in group)
            {
                if (listItem.Id == draggedItem.Id)
                    draggedOriginalY = cumulative;

                positions.Add((listItem, cumulative));
                cumulative += rowHeight;
            }
        }

        if (draggedOriginalY < 0 || positions.Count == 0) return null;

        var targetY = draggedOriginalY + totalY;

        ShoppingItem? closest = null;
        var bestDistance = double.MaxValue;
        foreach (var (candidateItem, top) in positions)
        {
            var distance = Math.Abs((top + rowHeight / 2) - targetY);
            if (distance < bestDistance)
            {
                bestDistance = distance;
                closest = candidateItem;
            }
        }

        return closest;
    }

    private async Task CommitPanDragAsync(ShoppingListViewModel vm)
    {
        var row = _draggedRow;
        var target = vm.DropTargetItem;
        _draggedRow = null;

        if (row is not null)
        {
            await row.ScaleToAsync(1.0, 120, Easing.CubicOut);
            await row.TranslateToAsync(0, 0, 220, Easing.SpringOut);
            row.ZIndex = 0;
        }

        if (target is not null)
            await vm.DropOnItemCommand.ExecuteAsync(target);
        else
            vm.CancelDragCommand.Execute(null);
    }
}
