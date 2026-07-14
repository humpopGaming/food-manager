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
    private CancellationTokenSource? _toastCts;
    private CategoryRowViewModel? _draggedRow;

    [ObservableProperty] private bool _isLoading;
    [ObservableProperty] private string _newCategoryName = string.Empty;
    [ObservableProperty] private string _toastMessage = string.Empty;
    [ObservableProperty] private bool _isToastVisible;

    public bool CanAddCategory => !string.IsNullOrWhiteSpace(NewCategoryName);
    partial void OnNewCategoryNameChanged(string value) => OnPropertyChanged(nameof(CanAddCategory));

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
    private async Task CommitAddCategoryAsync()
    {
        var name = NewCategoryName.Trim();
        NewCategoryName = string.Empty;

        if (string.IsNullOrWhiteSpace(name)) return;

        var category = new Category
        {
            Name = name,
            IsSystemDefault = false,
            CreatedAt = DateTimeOffset.UtcNow
        };
        var added = await _categoryService.AddAsync(category);

        // Keep the locked Uncategorised row last
        var lockedIndex = Categories.ToList().FindIndex(c => c.Category.IsSystemDefault);
        var row = new CategoryRowViewModel(added, CommitRenameAsync);
        if (lockedIndex >= 0)
            Categories.Insert(lockedIndex, row);
        else
            Categories.Add(row);

        ShowToast($"{added.Name} added");
    }

    // ── Rename (inline) ───────────────────────────────────────────────────────

    private async Task CommitRenameAsync(CategoryRowViewModel row)
    {
        var renamed = row.Category with { Name = row.EditingName.Trim() };
        var updated = await _categoryService.UpdateAsync(renamed);
        row.Category = updated;
    }

    // ── Delete (swipe) ───────────────────────────────────────────────────────

    [RelayCommand]
    private async Task DeleteCategoryAsync(CategoryRowViewModel row)
    {
        if (row.Category.IsSystemDefault) return;

        try
        {
            await _categoryService.DeleteAsync(row.Category.Id);
            Categories.Remove(row);
            ShowToast($"{row.Category.Name} moved to Uncategorised");
        }
        catch (InvalidOperationException)
        {
            // System-default categories can't be deleted; nothing to do here.
        }
    }

    // ── Reorder (pan-driven drag) ────────────────────────────────────────────
    // DragOverRow moves the row live in the collection as the drag crosses each
    // neighbor (no persistence — cheap, called on every step). CommitDrag persists
    // the final order once the finger lifts.

    [RelayCommand]
    private void StartDrag(CategoryRowViewModel row) => _draggedRow = row;

    [RelayCommand]
    private void DragOverRow(CategoryRowViewModel targetRow)
    {
        var dragged = _draggedRow;
        if (dragged is null || dragged == targetRow || targetRow.IsLocked) return;

        var oldIndex = Categories.IndexOf(dragged);
        var newIndex = Categories.IndexOf(targetRow);
        if (oldIndex < 0 || newIndex < 0) return;

        Categories.Move(oldIndex, newIndex);
    }

    [RelayCommand]
    private async Task CommitDragAsync()
    {
        _draggedRow = null;
        await _categoryService.ReorderAsync(Categories.Select(r => r.Category.Id).ToList());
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
}
