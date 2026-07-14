using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class SettingsViewModel : ObservableObject
{
    private readonly AppSettingsService _settings;

    public string AppVersion { get; } = AppInfo.VersionString;

    public ObservableCollection<SettingOption> AutoDeleteOptions { get; } = [];
    public ObservableCollection<SettingOption> ItemSizeOptions { get; } = [];

    public SettingsViewModel(AppSettingsService settings)
    {
        _settings = settings;
        BuildOptions();
    }

    private void BuildOptions()
    {
        AutoDeleteOptions.Clear();
        var currentAutoDelete = _settings.AutoDeleteMinutes;
        AddOption(AutoDeleteOptions, "After 5 minutes", nameof(AutoDeleteMinutes.Five), currentAutoDelete == AutoDeleteMinutes.Five);
        AddOption(AutoDeleteOptions, "After 10 minutes", nameof(AutoDeleteMinutes.Ten), currentAutoDelete == AutoDeleteMinutes.Ten);
        AddOption(AutoDeleteOptions, "After 20 minutes", nameof(AutoDeleteMinutes.Twenty), currentAutoDelete == AutoDeleteMinutes.Twenty);
        AddOption(AutoDeleteOptions, "After 30 minutes", nameof(AutoDeleteMinutes.Thirty), currentAutoDelete == AutoDeleteMinutes.Thirty);

        ItemSizeOptions.Clear();
        var currentSize = _settings.ListItemSize;
        AddOption(ItemSizeOptions, "Small", nameof(ListItemSize.Small), currentSize == ListItemSize.Small);
        AddOption(ItemSizeOptions, "Medium", nameof(ListItemSize.Medium), currentSize == ListItemSize.Medium);
        AddOption(ItemSizeOptions, "Large", nameof(ListItemSize.Large), currentSize == ListItemSize.Large);
    }

    private static void AddOption(ObservableCollection<SettingOption> options, string label, string value, bool selected) =>
        options.Add(new SettingOption { Label = label, Value = value, IsSelected = selected });

    [RelayCommand]
    private void SelectAutoDelete(SettingOption option)
    {
        if (Enum.TryParse<AutoDeleteMinutes>(option.Value, out var v))
            _settings.AutoDeleteMinutes = v;
        foreach (var o in AutoDeleteOptions) o.IsSelected = o == option;
    }

    [RelayCommand]
    private void SelectItemSize(SettingOption option)
    {
        if (Enum.TryParse<ListItemSize>(option.Value, out var v))
            _settings.ListItemSize = v;
        foreach (var o in ItemSizeOptions) o.IsSelected = o == option;
    }

    [RelayCommand]
    private void Refresh() => BuildOptions();
}
