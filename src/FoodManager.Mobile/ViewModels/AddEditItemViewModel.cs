using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using FoodManager.Shared.Services;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

/// <summary>
/// Supports both Add mode (no itemId) and Edit mode (itemId query parameter).
/// </summary>
[QueryProperty(nameof(ItemId), "itemId")]
public partial class AddEditItemViewModel : ObservableObject
{
    private static readonly Guid UncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IShoppingListService _shoppingListService;
    private readonly ICategoryService _categoryService;
    private readonly IAiCategorizationService _aiService;

    private Guid? _editingId;
    private Guid? _editingItemCategoryId;

    [ObservableProperty]
    private string? _itemId; // Set via Shell query parameter

    partial void OnItemIdChanged(string? value)
    {
        if (Guid.TryParse(value, out var id))
            _ = LoadItemForEditAsync(id);
    }

    [ObservableProperty]
    private string _itemName = string.Empty;

    [ObservableProperty]
    private decimal? _quantity;

    [ObservableProperty]
    private string? _unit;

    [ObservableProperty]
    private Category? _selectedCategory;

    [ObservableProperty]
    private bool _isSaving;

    [ObservableProperty]
    private bool _isEditMode;

    [ObservableProperty]
    private string? _aiSuggestion;

    public ObservableCollection<Category> Categories { get; } = [];

    public AddEditItemViewModel(
        IShoppingListService shoppingListService,
        ICategoryService categoryService,
        IAiCategorizationService aiService)
    {
        _shoppingListService = shoppingListService;
        _categoryService = categoryService;
        _aiService = aiService;
    }

    [RelayCommand]
    private async Task LoadCategoriesAsync()
    {
        var cats = await _categoryService.GetAllOrderedAsync();
        Categories.Clear();
        foreach (var c in cats) Categories.Add(c);
        // Re-apply selection after reload in case LoadItemForEditAsync ran first
        if (_editingItemCategoryId.HasValue)
            SelectedCategory = Categories.FirstOrDefault(c => c.Id == _editingItemCategoryId.Value);
    }

    [RelayCommand]
    private async Task SuggestCategoryAsync()
    {
        if (string.IsNullOrWhiteSpace(ItemName)) return;
        var categoryId = await _aiService.SuggestCategoryAsync(ItemName, Categories);
        var suggested = Categories.FirstOrDefault(c => c.Id == categoryId);
        AiSuggestion = suggested?.Name ?? string.Empty;
        SelectedCategory = suggested;
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(ItemName)) return;

        IsSaving = true;
        try
        {
            if (IsEditMode && _editingId.HasValue)
            {
                var all = await _shoppingListService.GetAllAsync();
                var existing = all.FirstOrDefault(i => i.Id == _editingId.Value);
                if (existing is null) return;

                var updated = existing with
                {
                    Name = ItemName.Trim(),
                    Quantity = Quantity,
                    Unit = Unit,
                    CategoryId = SelectedCategory?.Id ?? existing.CategoryId,
                    UpdatedAt = DateTimeOffset.UtcNow
                };
                await _shoppingListService.UpdateAsync(updated);
            }
            else
            {
                var item = new ShoppingItem
                {
                    Name = ItemName.Trim(),
                    Quantity = Quantity,
                    Unit = Unit,
                    CategoryId = SelectedCategory?.Id ?? UncategorizedId,
                    Source = ItemSource.Manual,
                    CreatedAt = DateTimeOffset.UtcNow,
                    UpdatedAt = DateTimeOffset.UtcNow
                };
                await _shoppingListService.AddAsync(item);
            }

            await Shell.Current.GoToAsync("..");
        }
        catch (DuplicateItemException ex)
        {
            await Shell.Current.DisplayAlertAsync("Duplicate Item",
                $"'{ex.ItemName}' is already on your shopping list.", "OK");
        }
        finally { IsSaving = false; }
    }

    [RelayCommand]
    private async Task DeleteAsync()
    {
        if (!IsEditMode || !_editingId.HasValue) return;

        IsSaving = true;
        try
        {
            await _shoppingListService.DeleteAsync(_editingId.Value);
            await Shell.Current.GoToAsync("..");
        }
        finally { IsSaving = false; }
    }

    [RelayCommand]
    private Task CancelAsync() => Shell.Current.GoToAsync("..");

    // ── Private helpers ───────────────────────────────────────────────────────

    private async Task LoadItemForEditAsync(Guid id)
    {
        _editingId = id;
        IsEditMode = true;

        var all = await _shoppingListService.GetAllAsync();
        var item = all.FirstOrDefault(i => i.Id == id);
        if (item is null) return;

        ItemName = item.Name;
        Quantity = item.Quantity;
        Unit = item.Unit;
        _editingItemCategoryId = item.CategoryId;
        // Apply immediately if categories already loaded; LoadCategoriesAsync re-applies otherwise
        SelectedCategory = Categories.FirstOrDefault(c => c.Id == item.CategoryId);
    }
}
