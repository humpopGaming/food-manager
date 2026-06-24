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

    public bool CanDelete =>
        !string.Equals(Category.Name, "Uncategorized", StringComparison.OrdinalIgnoreCase);

    public CategoryRowViewModel(Category category, Func<CategoryRowViewModel, Task> onCommitRename)
    {
        _category = category;
        _onCommitRename = onCommitRename;
    }

    partial void OnCategoryChanged(Category value) => OnPropertyChanged(nameof(CanDelete));

    [RelayCommand]
    private void StartEdit()
    {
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
