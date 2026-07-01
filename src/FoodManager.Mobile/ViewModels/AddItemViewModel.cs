using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Services;
using FoodManager.Shared.Models;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class AddItemViewModel : ObservableObject
{
    private readonly IShoppingListService _shoppingListService;
    private readonly ICategoryService _categoryService;
    private readonly IAiCategorizationService _aiService;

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

    public ObservableCollection<Category> Categories { get; } = new();

    public AddItemViewModel(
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
    }

    [RelayCommand]
    private async Task SuggestCategoryAsync()
    {
        if (string.IsNullOrWhiteSpace(ItemName) || Categories.Count == 0) return;
        var categoryId = await _aiService.SuggestCategoryAsync(ItemName, Categories);
        SelectedCategory = Categories.FirstOrDefault(c => c.Id == categoryId);
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(ItemName)) return;

        IsSaving = true;
        try
        {
            // Auto-categorise if no category was manually selected
            Guid categoryId;
            if (SelectedCategory is not null)
            {
                categoryId = SelectedCategory.Id;
            }
            else
            {
                categoryId = Categories.Count > 0
                    ? await _aiService.SuggestCategoryAsync(ItemName, Categories)
                    : Guid.Empty;
            }

            var item = new ShoppingItem
            {
                Name = ItemName.Trim(),
                Quantity = Quantity,
                Unit = Unit,
                CategoryId = categoryId,
                Source = ItemSource.Manual,
                IsPurchased = false,
                CreatedAt = DateTimeOffset.UtcNow,
                UpdatedAt = DateTimeOffset.UtcNow
            };
            await _shoppingListService.AddAsync(item);
            await Shell.Current.GoToAsync("..");
        }
        finally { IsSaving = false; }
    }

    [RelayCommand]
    private Task CancelAsync() => Shell.Current.GoToAsync("..");
}
