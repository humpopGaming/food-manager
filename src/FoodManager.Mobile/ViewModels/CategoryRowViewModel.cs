using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Shared.Models;

namespace FoodManager.Mobile.ViewModels;

public partial class CategoryRowViewModel : ObservableObject
{
    private readonly Func<CategoryRowViewModel, Task> _onCommitRename;

    [ObservableProperty] private Category _category;
    [ObservableProperty] private bool _isEditing;
    [ObservableProperty] private string _editingName = string.Empty;

    public bool CanDelete => !Category.IsSystemDefault;
    public bool CanEdit => !Category.IsSystemDefault;
    public bool IsLocked => Category.IsSystemDefault;

    public CategoryRowViewModel(Category category, Func<CategoryRowViewModel, Task> onCommitRename)
    {
        _category = category;
        _onCommitRename = onCommitRename;
    }

    partial void OnCategoryChanged(Category value)
    {
        OnPropertyChanged(nameof(CanDelete));
        OnPropertyChanged(nameof(CanEdit));
        OnPropertyChanged(nameof(IsLocked));
    }

    [RelayCommand]
    private void StartEdit()
    {
        if (Category.IsSystemDefault) return;
        EditingName = Category.Name;
        IsEditing = true;
    }

    [RelayCommand]
    private async Task CommitRenameAsync()
    {
        IsEditing = false;
        if (!string.IsNullOrWhiteSpace(EditingName) &&
            EditingName.Trim() != Category.Name)
        {
            await _onCommitRename(this);
        }
    }
}
