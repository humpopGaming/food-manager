using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class CategoryManagementViewModel : ObservableObject
{
    private readonly ICategoryService _categoryService;

    [ObservableProperty]
    private bool _isLoading;

    [ObservableProperty]
    private string _newCategoryName = string.Empty;

    public ObservableCollection<Category> Categories { get; } = [];

    public CategoryManagementViewModel(ICategoryService categoryService)
    {
        _categoryService = categoryService;
    }

    [RelayCommand]
    private async Task LoadAsync()
    {
        IsLoading = true;
        try
        {
            var cats = await _categoryService.GetAllOrderedAsync();
            Categories.Clear();
            foreach (var c in cats) Categories.Add(c);
        }
        finally { IsLoading = false; }
    }

    [RelayCommand]
    private async Task AddCategoryAsync()
    {
        if (string.IsNullOrWhiteSpace(NewCategoryName)) return;

        var category = new Category
        {
            Name = NewCategoryName.Trim(),
            IsSystemDefault = false,
            CreatedAt = DateTimeOffset.UtcNow
        };
        var added = await _categoryService.AddAsync(category);
        Categories.Add(added);
        NewCategoryName = string.Empty;
    }

    [RelayCommand]
    private async Task RenameCategoryAsync(Category category)
    {
        var result = await Shell.Current.DisplayPromptAsync(
            "Rename Category",
            "Enter a new name:",
            initialValue: category.Name);

        if (string.IsNullOrWhiteSpace(result)) return;

        var renamed = category with { Name = result.Trim() };
        var updated = await _categoryService.UpdateAsync(renamed);
        var idx = Categories.IndexOf(category);
        if (idx >= 0) Categories[idx] = updated;
    }

    [RelayCommand]
    private async Task DeleteCategoryAsync(Category category)
    {
        if (category.IsSystemDefault)
        {
            await Shell.Current.DisplayAlertAsync(
                "Cannot Delete",
                $"'{category.Name}' is a system category and cannot be deleted.",
                "OK");
            return;
        }

        var confirm = await Shell.Current.DisplayAlertAsync(
            "Delete Category",
            $"Delete '{category.Name}'? Items will be moved to Uncategorized.",
            "Delete",
            "Cancel");

        if (!confirm) return;

        await _categoryService.DeleteAsync(category.Id);
        Categories.Remove(category);
    }

    [RelayCommand]
    private async Task ReorderAsync(IList<Guid> orderedIds)
    {
        await _categoryService.ReorderAsync(orderedIds);
        var cats = await _categoryService.GetAllOrderedAsync();
        Categories.Clear();
        foreach (var c in cats) Categories.Add(c);
    }
}
