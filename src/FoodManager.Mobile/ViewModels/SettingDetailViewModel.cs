using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;
using System.Collections.ObjectModel;

namespace FoodManager.Mobile.ViewModels;

public partial class SettingOption : ObservableObject
{
    public string Label { get; init; } = string.Empty;
    public string Value { get; init; } = string.Empty;
    [ObservableProperty] private bool _isSelected;
}

[QueryProperty(nameof(Key), "key")]
public partial class SettingDetailViewModel : ObservableObject
{
    private readonly AppSettingsService _settings;

    [ObservableProperty] private string? _key;
    [ObservableProperty] private string _title = string.Empty;
    [ObservableProperty] private string? _description;

    public ObservableCollection<SettingOption> Options { get; } = [];

    public SettingDetailViewModel(AppSettingsService settings)
    {
        _settings = settings;
    }

    partial void OnKeyChanged(string? value) => BuildOptions(value);

    private void BuildOptions(string? key)
    {
        Options.Clear();
        switch (key)
        {
            case "theme":
                Title = "Theme";
                Description = "Choose the app's colour scheme.";
                var currentTheme = _settings.Theme.ToString();
                AddOptions(["System", "Light", "Dark"], currentTheme);
                break;

            case "crossoff":
                Title = "Cross Off Items";
                Description = "Choose how a tap marks an item as collected.";
                var currentCross = _settings.CrossOffMode == CrossOffMode.SingleTap ? "SingleTap" : "DoubleTap";
                AddOption("Single tap", "SingleTap", currentCross);
                AddOption("Double tap", "DoubleTap", currentCross);
                break;

            case "quantityunit":
                Title = "Quantity Units";
                Description = "Choose how quantities are measured.";
                var currentUnit = _settings.QuantityUnit.ToString();
                AddOption("Metric (kg, litres, ml)", "Metric", currentUnit);
                AddOption("Imperial (lbs, pints, fl oz)", "Imperial", currentUnit);
                break;

            case "firstday":
                Title = "First Day of Week";
                Description = null;
                var currentDay = _settings.FirstDayOfWeek.ToString();
                foreach (DayOfWeek day in Enum.GetValues<DayOfWeek>())
                    AddOption(day.ToString(), day.ToString(), currentDay);
                break;

            case "autodelete":
                Title = "Auto-delete Checked Items";
                Description = "Choose how long checked items stay on the list before they're removed automatically.";
                var currentAutoDelete = _settings.AutoDeleteMinutes.ToString();
                AddOption("5 minutes", nameof(AutoDeleteMinutes.Five), currentAutoDelete);
                AddOption("10 minutes", nameof(AutoDeleteMinutes.Ten), currentAutoDelete);
                AddOption("20 minutes", nameof(AutoDeleteMinutes.Twenty), currentAutoDelete);
                AddOption("30 minutes", nameof(AutoDeleteMinutes.Thirty), currentAutoDelete);
                break;

            case "itemsize":
                Title = "List Item Size";
                Description = "Controls row height and text size on the Shopping list and Categories screens.";
                var currentSize = _settings.ListItemSize.ToString();
                AddOption("Small", nameof(ListItemSize.Small), currentSize);
                AddOption("Medium", nameof(ListItemSize.Medium), currentSize);
                AddOption("Large", nameof(ListItemSize.Large), currentSize);
                break;
        }
    }

    private void AddOptions(IEnumerable<string> values, string current)
    {
        foreach (var v in values) AddOption(v, v, current);
    }

    private void AddOption(string label, string value, string current) =>
        Options.Add(new SettingOption { Label = label, Value = value, IsSelected = value == current });

    [RelayCommand]
    private async Task SelectOptionAsync(SettingOption option)
    {
        foreach (var o in Options) o.IsSelected = o == option;

        switch (Key)
        {
            case "theme":
                if (Enum.TryParse<AppColorTheme>(option.Value, out var theme))
                    _settings.Theme = theme;
                break;
            case "crossoff":
                _settings.CrossOffMode = option.Value == "SingleTap"
                    ? CrossOffMode.SingleTap : CrossOffMode.DoubleTap;
                break;
            case "quantityunit":
                _settings.QuantityUnit = option.Value == "Metric"
                    ? QuantityUnit.Metric : QuantityUnit.Imperial;
                break;
            case "firstday":
                if (Enum.TryParse<DayOfWeek>(option.Value, out var day))
                    _settings.FirstDayOfWeek = day;
                break;
            case "autodelete":
                if (Enum.TryParse<AutoDeleteMinutes>(option.Value, out var autoDelete))
                    _settings.AutoDeleteMinutes = autoDelete;
                break;
            case "itemsize":
                if (Enum.TryParse<ListItemSize>(option.Value, out var size))
                    _settings.ListItemSize = size;
                break;
        }

        await Shell.Current.GoToAsync("..");
    }
}
