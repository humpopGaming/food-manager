using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using FoodManager.Shared.Models;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class CategoriesViewModel : ObservableObject
{
    private readonly ICategoryService _categoryService;

    [ObservableProperty]
    private bool _isLoading;

    public ObservableCollection<Category> Categories { get; } = new();

    public CategoriesViewModel(ICategoryService categoryService)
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
}
