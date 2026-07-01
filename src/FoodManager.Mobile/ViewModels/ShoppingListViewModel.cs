using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class ShoppingListViewModel : ObservableObject
{
    private readonly IShoppingListService _shoppingListService;
    private readonly ICategoryService _categoryService;
    private readonly IAiCategorizationService _aiService;
    private readonly ICorrectionService _correctionService;
    private readonly UndoDeleteService _undoService = new();

    private readonly List<ShoppingItem> _allItems = [];
    private List<Category> _allCategories = [];

    private CancellationTokenSource? _undoCts;

    [ObservableProperty] private bool _isLoading;
    [ObservableProperty] private bool _isAddingItem;
    [ObservableProperty] private string _newItemName = string.Empty;
    [ObservableProperty] private ShoppingItem? _pendingUndoItem;
    [ObservableProperty] private string _undoMessage = string.Empty;
    [ObservableProperty] private ShoppingItem? _draggedItem;
    [ObservableProperty] private ShoppingItem? _dropTargetItem;

    public bool IsListEmpty => GroupedItems.Count == 0;
    public bool IsDragging => DraggedItem is not null;

    partial void OnDraggedItemChanged(ShoppingItem? value) => OnPropertyChanged(nameof(IsDragging));

    public ObservableCollection<ShoppingItemGroup> GroupedItems { get; } = [];

    public ShoppingListViewModel(
        IShoppingListService shoppingListService,
        ICategoryService categoryService,
        IAiCategorizationService aiService,
        ICorrectionService correctionService)
    {
        _shoppingListService = shoppingListService;
        _categoryService = categoryService;
        _aiService = aiService;
        _correctionService = correctionService;
    }

    [RelayCommand]
    private async Task LoadAsync()
    {
        IsLoading = true;
        try
        {
            _allCategories = [.. (await _categoryService.GetAllOrderedAsync())];
            var items = await _shoppingListService.GetAllAsync();
            _allItems.Clear();
            _allItems.AddRange(items);
            RebuildGroups();
        }
        finally { IsLoading = false; }
    }

    // ── Inline add ─────────────────────────────────────────────────────────────

    [RelayCommand]
    private void StartAddItem()
    {
        NewItemName = string.Empty;
        IsAddingItem = true;
    }

    [RelayCommand]
    private void CancelAddItem()
    {
        IsAddingItem = false;
        NewItemName = string.Empty;
    }

    [RelayCommand]
    private async Task CommitAddItemAsync()
    {
        var name = NewItemName.Trim();
        IsAddingItem = false;
        NewItemName = string.Empty;

        if (string.IsNullOrWhiteSpace(name)) return;

        var categoryId = await _aiService.SuggestCategoryAsync(name, _allCategories);

        var item = new ShoppingItem
        {
            Name = name,
            CategoryId = categoryId,
            Source = ItemSource.Manual,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        var added = await _shoppingListService.AddAsync(item);
        _allItems.Add(added);
        RebuildGroups();
    }

    // ── Item interactions ──────────────────────────────────────────────────────

    [RelayCommand]
    private async Task TogglePurchasedAsync(ShoppingItem item)
    {
        var updated = item with { IsPurchased = !item.IsPurchased, UpdatedAt = DateTimeOffset.UtcNow };
        await _shoppingListService.UpdateAsync(updated);
        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;
        RebuildGroups();
    }

    [RelayCommand]
    private async Task DeleteItemAsync(ShoppingItem item)
    {
        // Guard: Mode="Execute" SwipeView can fire Invoked more than once per gesture
        if (!_allItems.Any(i => i.Id == item.Id)) return;

        ClearPendingUndo();

        // Remove from UI synchronously — this runs before the first await so the
        // CollectionView updates in the same frame as the swipe animation completing
        _allItems.RemoveAll(i => i.Id == item.Id);
        RebuildGroups();

        // Stage for undo before the I/O so the toast appears immediately
        _undoService.Stage(item);
        PendingUndoItem = item;
        UndoMessage = $"\"{item.Name}\" deleted";

        _undoCts = new CancellationTokenSource();
        var token = _undoCts.Token;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(4000, token);
                MainThread.BeginInvokeOnMainThread(ClearPendingUndo);
            }
            catch (OperationCanceledException) { }
        }, token);

        // Delete from service last — does not block any of the UI work above
        await _shoppingListService.DeleteAsync(item.Id);
    }

    [RelayCommand]
    private async Task UndoDeleteAsync()
    {
        _undoCts?.Cancel();
        _undoCts = null;

        var restored = _undoService.Undo();
        PendingUndoItem = null;

        if (restored is null) return;

        var added = await _shoppingListService.AddAsync(restored);
        _allItems.Add(added);
        RebuildGroups();
    }

    // Called when navigating away — item was already deleted eagerly, just clear the toast state
    public Task CommitPendingUndoAsync()
    {
        ClearPendingUndo();
        return Task.CompletedTask;
    }

    private void ClearPendingUndo()
    {
        _undoCts?.Cancel();
        _undoCts = null;
        _undoService.Commit();
        PendingUndoItem = null;
    }

    [RelayCommand]
    private void StartDrag(ShoppingItem item) => DraggedItem = item;

    [RelayCommand]
    private void CancelDrag()
    {
        DraggedItem = null;
        DropTargetItem = null;
        ClearHoverTargets();
    }

    [RelayCommand]
    private void DragOverCategory(Category target)
    {
        DropTargetItem = null;
        foreach (var group in GroupedItems)
            group.IsHoverTarget = group.Category.Id == target.Id;
    }

    [RelayCommand]
    private void DragOverItem(ShoppingItem target)
    {
        DropTargetItem = target;
        ClearHoverTargets();
    }

    [RelayCommand]
    private void DragLeave()
    {
        DropTargetItem = null;
        ClearHoverTargets();
    }

    [RelayCommand]
    private async Task DropOnCategoryAsync(Category target)
    {
        var item = DraggedItem;
        DraggedItem = null;
        DropTargetItem = null;
        ClearHoverTargets();
        if (item is null || item.CategoryId == target.Id) return;

        var updated = item with { CategoryId = target.Id, UpdatedAt = DateTimeOffset.UtcNow };
        await _correctionService.RecordAsync(item.Name, item.CategoryId, target.Id);

        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;

        await _shoppingListService.SaveAllAsync(_allItems.AsReadOnly());
        RebuildGroups();
    }

    [RelayCommand]
    private async Task DropOnItemAsync(ShoppingItem targetItem)
    {
        var item = DraggedItem;
        DraggedItem = null;
        DropTargetItem = null;
        ClearHoverTargets();
        if (item is null || item.Id == targetItem.Id) return;

        // Remove from current position
        _allItems.RemoveAll(i => i.Id == item.Id);

        // Resolve updated item (may need a new CategoryId)
        var updatedItem = item.CategoryId != targetItem.CategoryId
            ? item with { CategoryId = targetItem.CategoryId, UpdatedAt = DateTimeOffset.UtcNow }
            : item;

        if (item.CategoryId != targetItem.CategoryId)
            await _correctionService.RecordAsync(item.Name, item.CategoryId, targetItem.CategoryId);

        // Insert just before the target item in the flat list
        var insertAt = _allItems.FindIndex(i => i.Id == targetItem.Id);
        if (insertAt < 0) insertAt = _allItems.Count;
        _allItems.Insert(insertAt, updatedItem);

        await _shoppingListService.SaveAllAsync(_allItems.AsReadOnly());
        RebuildGroups();
    }

    private void ClearHoverTargets()
    {
        foreach (var group in GroupedItems)
            group.IsHoverTarget = false;
    }

    [RelayCommand]
    private async Task ClearPurchasedAsync()
    {
        await _shoppingListService.ClearPurchasedAsync();
        _allItems.RemoveAll(i => i.IsPurchased);
        RebuildGroups();
    }

    [RelayCommand]
    private Task EditItemAsync(ShoppingItem item) =>
        Shell.Current.GoToAsync($"AddEditItem?itemId={item.Id}");

    [RelayCommand]
    private Task NavigateToAddItemAsync() =>
        Shell.Current.GoToAsync("AddItemPage");

    // ── Helpers ────────────────────────────────────────────────────────────────

    private void RebuildGroups()
    {
        GroupedItems.Clear();
        foreach (var cat in _allCategories.OrderBy(c => c.DisplayOrder))
        {
            var group = new ShoppingItemGroup(cat, _allItems.Where(i => i.CategoryId == cat.Id));
            if (group.Count > 0)
                GroupedItems.Add(group);
        }
        OnPropertyChanged(nameof(IsListEmpty));
    }
}
