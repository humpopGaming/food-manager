using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using System.Collections.ObjectModel;
using System.Globalization;

namespace FoodManager.Mobile.ViewModels;

public partial class ShoppingListViewModel : ObservableObject
{
    private readonly IShoppingListService _shoppingListService;
    private readonly ICategoryService _categoryService;
    private readonly IAiCategorizationService _aiService;
    private readonly ICorrectionService _correctionService;
    private readonly AppSettingsService _settingsService;
    private readonly UndoDeleteService _undoService = new();

    private readonly List<ShoppingItem> _allItems = [];
    private List<Category> _allCategories = [];

    private CancellationTokenSource? _undoCts;
    private CancellationTokenSource? _toastCts;
    private IDispatcherTimer? _autoDeleteTimer;

    [ObservableProperty] private bool _isLoading;
    [ObservableProperty] private string _newItemName = string.Empty;
    [ObservableProperty] private ShoppingItem? _pendingUndoItem;
    [ObservableProperty] private string _undoMessage = string.Empty;
    [ObservableProperty] private ShoppingItem? _draggedItem;
    [ObservableProperty] private ShoppingItem? _dropTargetItem;
    [ObservableProperty] private bool _isCheckedSectionExpanded;
    [ObservableProperty] private string _toastMessage = string.Empty;
    [ObservableProperty] private bool _isToastVisible;

    public bool CanAdd => !string.IsNullOrWhiteSpace(NewItemName);
    partial void OnNewItemNameChanged(string value) => OnPropertyChanged(nameof(CanAdd));

    public bool IsListEmpty => _allItems.Count == 0;
    public bool AllGrabbed => _allItems.Count > 0 && GroupedItems.Count == 0 && CheckedItems.Count > 0;
    public bool IsDragging => DraggedItem is not null;

    public int CheckedCount => CheckedItems.Count;
    public int TotalCount => _allItems.Count;
    public double ProgressFraction => TotalCount == 0 ? 0 : (double)CheckedCount / TotalCount;

    public string AutoDeleteReminder => _settingsService.AutoDeleteMinutes switch
    {
        Services.AutoDeleteMinutes.Five => "Checked items auto-delete after 5 minutes.",
        Services.AutoDeleteMinutes.Twenty => "Checked items auto-delete after 20 minutes.",
        Services.AutoDeleteMinutes.Thirty => "Checked items auto-delete after 30 minutes.",
        _ => "Checked items auto-delete after 10 minutes."
    };

    partial void OnDraggedItemChanged(ShoppingItem? value) => OnPropertyChanged(nameof(IsDragging));

    public ObservableCollection<ShoppingItemGroup> GroupedItems { get; } = [];
    public ObservableCollection<ShoppingItem> CheckedItems { get; } = [];

    public ShoppingListViewModel(
        IShoppingListService shoppingListService,
        ICategoryService categoryService,
        IAiCategorizationService aiService,
        ICorrectionService correctionService,
        AppSettingsService settingsService)
    {
        _shoppingListService = shoppingListService;
        _categoryService = categoryService;
        _aiService = aiService;
        _correctionService = correctionService;
        _settingsService = settingsService;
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
            StartAutoDeleteSweep();
        }
        finally { IsLoading = false; }
    }

    public void StopAutoDeleteSweep()
    {
        _autoDeleteTimer?.Stop();
        _autoDeleteTimer = null;
    }

    private void StartAutoDeleteSweep()
    {
        if (_autoDeleteTimer is not null) return;
        _autoDeleteTimer = Application.Current?.Dispatcher.CreateTimer();
        if (_autoDeleteTimer is null) return;
        _autoDeleteTimer.Interval = TimeSpan.FromSeconds(20);
        _autoDeleteTimer.Tick += async (_, _) => await SweepAutoDeleteAsync();
        _autoDeleteTimer.Start();
    }

    private async Task SweepAutoDeleteAsync()
    {
        var thresholdMinutes = (int)_settingsService.AutoDeleteMinutes;
        var cutoff = DateTimeOffset.UtcNow.AddMinutes(-thresholdMinutes);

        var toRemove = _allItems
            .Where(i => i.IsPurchased && i.CheckedAt is not null && i.CheckedAt.Value <= cutoff)
            .ToList();

        if (toRemove.Count == 0) return;

        foreach (var item in toRemove)
        {
            await _shoppingListService.DeleteAsync(item.Id);
            _allItems.RemoveAll(i => i.Id == item.Id);
        }
        RebuildGroups();
    }

    // ── Inline add ─────────────────────────────────────────────────────────────

    [RelayCommand]
    private async Task CommitAddItemAsync()
    {
        var rawName = NewItemName.Trim();
        NewItemName = string.Empty;

        if (string.IsNullOrWhiteSpace(rawName)) return;

        var name = CultureInfo.CurrentCulture.TextInfo.ToTitleCase(rawName.ToLowerInvariant());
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

        var categoryName = _allCategories.FirstOrDefault(c => c.Id == categoryId)?.Name ?? "Uncategorised";
        ShowToast($"Sorted into {categoryName}");
    }

    public string ToastActionText => "AI";

    // ── Item interactions ──────────────────────────────────────────────────────

    [RelayCommand]
    private async Task TogglePurchasedAsync(ShoppingItem item)
    {
        var nowPurchased = !item.IsPurchased;
        var updated = item with
        {
            IsPurchased = nowPurchased,
            CheckedAt = nowPurchased ? DateTimeOffset.UtcNow : null,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        await _shoppingListService.UpdateAsync(updated);
        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;
        RebuildGroups();
    }

    [RelayCommand]
    private async Task ToggleStruckAsync(ShoppingItem item)
    {
        var updated = item with { IsStruck = !item.IsStruck, UpdatedAt = DateTimeOffset.UtcNow };
        await _shoppingListService.UpdateAsync(updated);
        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;
        RebuildGroups();
    }

    [RelayCommand]
    private void ToggleCheckedSection() => IsCheckedSectionExpanded = !IsCheckedSectionExpanded;

    public async Task SaveItemDetailsAsync(ShoppingItem edits)
    {
        var existing = _allItems.FirstOrDefault(i => i.Id == edits.Id);
        if (existing is null) return;

        var updated = existing with
        {
            Name = string.IsNullOrWhiteSpace(edits.Name) ? existing.Name : edits.Name,
            Quantity = edits.Quantity,
            Unit = edits.Unit,
            Note = edits.Note,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        await _shoppingListService.UpdateAsync(updated);
        var idx = _allItems.FindIndex(i => i.Id == updated.Id);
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
        UndoMessage = $"\"{item.Name}\" removed";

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

    private void ShowToast(string message)
    {
        _toastCts?.Cancel();
        ToastMessage = message;
        IsToastVisible = true;

        _toastCts = new CancellationTokenSource();
        var token = _toastCts.Token;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(2500, token);
                MainThread.BeginInvokeOnMainThread(() => IsToastVisible = false);
            }
            catch (OperationCanceledException) { }
        }, token);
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

    // ── Helpers ────────────────────────────────────────────────────────────────

    private void RebuildGroups()
    {
        GroupedItems.Clear();
        foreach (var cat in _allCategories.OrderBy(c => c.DisplayOrder))
        {
            var group = new ShoppingItemGroup(cat, _allItems.Where(i => !i.IsPurchased && i.CategoryId == cat.Id));
            if (group.Count > 0)
                GroupedItems.Add(group);
        }

        CheckedItems.Clear();
        foreach (var item in _allItems.Where(i => i.IsPurchased))
            CheckedItems.Add(item);

        OnPropertyChanged(nameof(IsListEmpty));
        OnPropertyChanged(nameof(AllGrabbed));
        OnPropertyChanged(nameof(CheckedCount));
        OnPropertyChanged(nameof(TotalCount));
        OnPropertyChanged(nameof(ProgressFraction));
        OnPropertyChanged(nameof(AutoDeleteReminder));
    }
}
