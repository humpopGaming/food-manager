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

    private void OnSwipeItemInvoked(object sender, EventArgs e)
    {
        if (sender is not SwipeItem swipeItem) return;
        if (swipeItem.Parent is not SwipeItems swipeItems) return;
        if (swipeItems.Parent is not SwipeView swipeView) return;

        if (swipeView.BindingContext is CategoryRowViewModel row && BindingContext is CategoryManagementViewModel vm)
            _ = vm.DeleteCategoryCommand.ExecuteAsync(row);
    }

    // ── Drag-to-reorder (grip handle) ───────────────────────────────────────
    // Same pan-driven approach as ShoppingListPage: the row follows the finger
    // directly and eases into its slot on release.

    private VisualElement? _draggedRow;
    private const double EstimatedRowHeight = 55;

    private void OnGripPanUpdated(object? sender, PanUpdatedEventArgs e)
    {
        if (sender is not Label grip) return;
        if (grip.Parent is not Grid rowGrid) return;
        if (grip.BindingContext is not CategoryRowViewModel row) return;
        if (BindingContext is not CategoryManagementViewModel vm) return;
        if (row.IsLocked) return;

        switch (e.StatusType)
        {
            case GestureStatus.Started:
                _draggedRow = rowGrid;
                rowGrid.ZIndex = 100;
                vm.StartDragCommand.Execute(row);
                _ = rowGrid.ScaleToAsync(1.03, 100, Easing.CubicOut);
                break;

            case GestureStatus.Running:
                if (_draggedRow is null) return;
                _draggedRow.TranslationY = e.TotalY;

                var rowHeight = _draggedRow.Height > 0 ? _draggedRow.Height : EstimatedRowHeight;
                var steps = (int)Math.Round(e.TotalY / rowHeight);
                var hoverRow = FindRowOffsetFrom(vm, row, steps);
                if (hoverRow is not null)
                    vm.DragOverRowCommand.Execute(hoverRow);
                break;

            case GestureStatus.Completed:
            case GestureStatus.Canceled:
                _ = CommitPanDragAsync(vm);
                break;
        }
    }

    private static CategoryRowViewModel? FindRowOffsetFrom(CategoryManagementViewModel vm, CategoryRowViewModel row, int steps)
    {
        if (steps == 0) return null;

        var idx = vm.Categories.IndexOf(row);
        if (idx < 0) return null;

        var targetIdx = Math.Clamp(idx + steps, 0, vm.Categories.Count - 1);
        return vm.Categories[targetIdx];
    }

    private async Task CommitPanDragAsync(CategoryManagementViewModel vm)
    {
        var row = _draggedRow;
        _draggedRow = null;

        if (row is not null)
        {
            await row.ScaleToAsync(1.0, 120, Easing.CubicOut);
            await row.TranslateToAsync(0, 0, 220, Easing.SpringOut);
            row.ZIndex = 0;
        }

        await vm.CommitDragCommand.ExecuteAsync(null);
    }
}
