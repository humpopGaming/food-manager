using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class CategoryManagementViewModel : ObservableObject
{
    private readonly ICategoryService _categoryService;
    private readonly IShoppingListService _shoppingListService;

    [ObservableProperty] private bool _isLoading;
    [ObservableProperty] private bool _isAddingCategory;
    [ObservableProperty] private string _newCategoryName = string.Empty;

    public ObservableCollection<CategoryRowViewModel> Categories { get; } = [];

    public CategoryManagementViewModel(
        ICategoryService categoryService,
        IShoppingListService shoppingListService)
    {
        _categoryService = categoryService;
        _shoppingListService = shoppingListService;
    }

    [RelayCommand]
    private async Task LoadAsync()
    {
        IsLoading = true;
        try
        {
            var cats = await _categoryService.GetAllOrderedAsync();
            Categories.Clear();
            foreach (var c in cats)
                Categories.Add(new CategoryRowViewModel(c, CommitRenameAsync));
        }
        finally { IsLoading = false; }
    }

    // ── Add category ──────────────────────────────────────────────────────────

    [RelayCommand]
    private void StartAddCategory()
    {
        NewCategoryName = string.Empty;
        IsAddingCategory = true;
    }

    [RelayCommand]
    private void CancelAddCategory()
    {
        IsAddingCategory = false;
        NewCategoryName = string.Empty;
    }

    [RelayCommand]
    private async Task CommitAddCategoryAsync()
    {
        var name = NewCategoryName.Trim();
        IsAddingCategory = false;
        NewCategoryName = string.Empty;

        if (string.IsNullOrWhiteSpace(name)) return;

        var category = new Category
        {
            Name = name,
            IsSystemDefault = false,
            CreatedAt = DateTimeOffset.UtcNow
        };
        var added = await _categoryService.AddAsync(category);
        Categories.Add(new CategoryRowViewModel(added, CommitRenameAsync));
    }

    // ── Rename (inline) ───────────────────────────────────────────────────────

    private async Task CommitRenameAsync(CategoryRowViewModel row)
    {
        var renamed = row.Category with { Name = row.EditingName.Trim() };
        var updated = await _categoryService.UpdateAsync(renamed);
        row.Category = updated;
    }

    // ── Delete ────────────────────────────────────────────────────────────────

    [RelayCommand]
    private async Task DeleteCategoryAsync(CategoryRowViewModel row)
    {
        var category = row.Category;

        // Check if any items live under this category
        var items = await _shoppingListService.GetAllAsync();
        var itemsInCategory = items.Where(i => i.CategoryId == category.Id).ToList();

        string message = itemsInCategory.Count > 0
            ? $"'{category.Name}' has {itemsInCategory.Count} item(s). They will move to Uncategorized. Delete anyway?"
            : $"Delete '{category.Name}'?";

        var confirm = await Shell.Current.DisplayAlertAsync(
            "Delete Category", message, "Delete", "Cancel");

        if (!confirm) return;

        try
        {
            await _categoryService.DeleteAsync(category.Id);
            Categories.Remove(row);
        }
        catch (InvalidOperationException ex)
        {
            await Shell.Current.DisplayAlertAsync("Cannot Delete", ex.Message, "OK");
        }
    }

    // ── Reorder ───────────────────────────────────────────────────────────────

    [RelayCommand]
    private async Task ReorderAsync(IList<Guid> orderedIds)
    {
        await _categoryService.ReorderAsync(orderedIds);
        var cats = await _categoryService.GetAllOrderedAsync();
        Categories.Clear();
        foreach (var c in cats)
            Categories.Add(new CategoryRowViewModel(c, CommitRenameAsync));
    }
}
