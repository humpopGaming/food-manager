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
        // Cancel any in-progress undo and commit the previous deletion first
        await CommitPendingUndoAsync();

        // Optimistic remove from UI
        _allItems.RemoveAll(i => i.Id == item.Id);
        RebuildGroups();

        // Stage for undo
        _undoService.Stage(item);
        PendingUndoItem = item;
        UndoMessage = $"\"{item.Name}\" deleted";

        // Commit after 3 seconds unless undo is tapped
        _undoCts = new CancellationTokenSource();
        var token = _undoCts.Token;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(3000, token);
                await CommitPendingUndoAsync();
            }
            catch (OperationCanceledException) { }
        }, token);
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

    public async Task CommitPendingUndoAsync()
    {
        _undoCts?.Cancel();
        _undoCts = null;

        var item = _undoService.Undo();
        PendingUndoItem = null;

        if (item is not null)
            await _shoppingListService.DeleteAsync(item.Id);
    }

    [RelayCommand]
    private void StartDrag(ShoppingItem item) => DraggedItem = item;

    [RelayCommand]
    private void CancelDrag()
    {
        DraggedItem = null;
        ClearHoverTargets();
    }

    [RelayCommand]
    private void DragOverCategory(Category target)
    {
        foreach (var group in GroupedItems)
            group.IsHoverTarget = group.Category.Id == target.Id;
    }

    [RelayCommand]
    private void DragOverItem(ShoppingItem target)
    {
        foreach (var group in GroupedItems)
            group.IsHoverTarget = group.Category.Id == target.CategoryId;
    }

    [RelayCommand]
    private void DragLeave() => ClearHoverTargets();

    [RelayCommand]
    private async Task DropOnCategoryAsync(Category target)
    {
        var item = DraggedItem;
        DraggedItem = null;
        ClearHoverTargets();
        if (item is null || item.CategoryId == target.Id) return;
        await MoveItemToCategoryAsync((item, target));
    }

    [RelayCommand]
    private async Task DropOnItemAsync(ShoppingItem targetItem)
    {
        var item = DraggedItem;
        DraggedItem = null;
        ClearHoverTargets();
        if (item is null || item.CategoryId == targetItem.CategoryId) return;
        var target = _allCategories.FirstOrDefault(c => c.Id == targetItem.CategoryId);
        if (target is null) return;
        await MoveItemToCategoryAsync((item, target));
    }

    private void ClearHoverTargets()
    {
        foreach (var group in GroupedItems)
            group.IsHoverTarget = false;
    }

    [RelayCommand]
    private async Task MoveItemToCategoryAsync((ShoppingItem item, Category target) args)
    {
        var (item, target) = args;
        var originalCategoryId = item.CategoryId;

        var updated = item with { CategoryId = target.Id, UpdatedAt = DateTimeOffset.UtcNow };
        await _shoppingListService.UpdateAsync(updated);
        await _correctionService.RecordAsync(item.Name, originalCategoryId, target.Id);

        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;
        RebuildGroups();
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
