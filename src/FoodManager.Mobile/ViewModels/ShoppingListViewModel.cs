using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class ShoppingListViewModel : ObservableObject
{
    private readonly IShoppingListService _shoppingListService;
    private readonly ICategoryService _categoryService;
    private readonly ISignalRService _signalRService;

    // Flat backing list for SignalR delta updates
    private readonly List<ShoppingItem> _allItems = [];
    private List<Category> _allCategories = [];

    [ObservableProperty]
    private bool _isLoading;

    [ObservableProperty]
    private bool _isOffline;

    /// <summary>Grouped items for the CollectionView (IsGrouped=True).</summary>
    public ObservableCollection<ShoppingItemGroup> GroupedItems { get; } = [];

    public ShoppingListViewModel(
        IShoppingListService shoppingListService,
        ICategoryService categoryService,
        ISignalRService signalRService)
    {
        _shoppingListService = shoppingListService;
        _categoryService = categoryService;
        _signalRService = signalRService;

        _signalRService.Closed += (_, _) => IsOffline = true;
        _signalRService.Reconnected += (_, _) => IsOffline = false;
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

            // Subscribe to SignalR events (idempotent via -= then +=)
            _signalRService.ItemAdded -= OnItemAdded;
            _signalRService.ItemAdded += OnItemAdded;
            _signalRService.ItemUpdated -= OnItemUpdated;
            _signalRService.ItemUpdated += OnItemUpdated;
            _signalRService.ItemDeleted -= OnItemDeleted;
            _signalRService.ItemDeleted += OnItemDeleted;
            _signalRService.PurchasedCleared -= OnPurchasedCleared;
            _signalRService.PurchasedCleared += OnPurchasedCleared;

            // Connect to hub — silently ignore if API is unavailable (offline mode)
            if (!_signalRService.IsConnected)
            {
                try { await _signalRService.ConnectAsync("http://localhost:5000/hubs/shopping"); }
                catch { IsOffline = true; }
            }
        }
        finally { IsLoading = false; }
    }

    [RelayCommand]
    private async Task TogglePurchasedAsync(ShoppingItem item)
    {
        var updated = item with { IsPurchased = !item.IsPurchased };
        await _shoppingListService.UpdateAsync(updated);
        var idx = _allItems.FindIndex(i => i.Id == item.Id);
        if (idx >= 0) _allItems[idx] = updated;
        RebuildGroups();
    }

    [RelayCommand]
    private async Task DeleteItemAsync(ShoppingItem item)
    {
        await _shoppingListService.DeleteAsync(item.Id);
        _allItems.RemoveAll(i => i.Id == item.Id);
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
    private Task NavigateToAddItemAsync() =>
        Shell.Current.GoToAsync("AddEditItem");

    [RelayCommand]
    private Task EditItemAsync(ShoppingItem item) =>
        Shell.Current.GoToAsync($"AddEditItem?itemId={item.Id}");

    // ── SignalR event handlers ─────────────────────────────────────────────────

    private void OnItemAdded(object? sender, ShoppingItemDto dto)
    {
        if (_allItems.Any(i => i.Id == dto.Id)) return; // guard duplicate
        _allItems.Add(DtoToModel(dto));
        RebuildGroups();
    }

    private void OnItemUpdated(object? sender, ShoppingItemDto dto)
    {
        var idx = _allItems.FindIndex(i => i.Id == dto.Id);
        if (idx >= 0) _allItems[idx] = DtoToModel(dto);
        RebuildGroups();
    }

    private void OnItemDeleted(object? sender, Guid id)
    {
        _allItems.RemoveAll(i => i.Id == id);
        RebuildGroups();
    }

    private void OnPurchasedCleared(object? sender, EventArgs e)
    {
        _allItems.RemoveAll(i => i.IsPurchased);
        RebuildGroups();
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private void RebuildGroups()
    {
        GroupedItems.Clear();
        foreach (var cat in _allCategories.OrderBy(c => c.DisplayOrder))
        {
            var group = new ShoppingItemGroup(cat, _allItems.Where(i => i.CategoryId == cat.Id));
            if (group.Count > 0)
                GroupedItems.Add(group);
        }
    }

    private static ShoppingItem DtoToModel(ShoppingItemDto dto) =>
        new()
        {
            Id = dto.Id,
            Name = dto.Name,
            Quantity = dto.Quantity,
            Unit = dto.Unit,
            CategoryId = dto.CategoryId,
            Source = Enum.TryParse<ItemSource>(dto.Source, out var src) ? src : ItemSource.Manual,
            IsPurchased = dto.IsPurchased,
            CreatedAt = dto.CreatedAt,
            UpdatedAt = dto.UpdatedAt
        };
}
