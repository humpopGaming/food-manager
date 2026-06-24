using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FoodManager.Mobile.Services;

namespace FoodManager.Mobile.ViewModels;

public partial class SettingsViewModel : ObservableObject
{
    private readonly AppSettingsService _settings;

    [ObservableProperty] private string _accountEmail = string.Empty;
    [ObservableProperty] private bool _portraitLock;

    public string ThemeDisplay => _settings.Theme.ToString();
    public string CrossOffDisplay => _settings.CrossOffMode == CrossOffMode.SingleTap ? "Single tap" : "Double tap";
    public string QuantityUnitDisplay => _settings.QuantityUnit == QuantityUnit.Metric ? "Metric" : "Imperial";
    public string FirstDayDisplay => _settings.FirstDayOfWeek.ToString();

    public SettingsViewModel(AppSettingsService settings)
    {
        _settings = settings;
        AccountEmail = Preferences.Get("account_email", "Not signed in");
        PortraitLock = settings.PortraitLock;
    }

    partial void OnPortraitLockChanged(bool value) => _settings.PortraitLock = value;

    public void Refresh()
    {
        OnPropertyChanged(nameof(ThemeDisplay));
        OnPropertyChanged(nameof(CrossOffDisplay));
        OnPropertyChanged(nameof(QuantityUnitDisplay));
        OnPropertyChanged(nameof(FirstDayDisplay));
    }

    [RelayCommand]
    private Task NavigateToThemeAsync() =>
        Shell.Current.GoToAsync("SettingDetail?key=theme");

    [RelayCommand]
    private Task NavigateToCrossOffAsync() =>
        Shell.Current.GoToAsync("SettingDetail?key=crossoff");

    [RelayCommand]
    private Task NavigateToQuantityUnitAsync() =>
        Shell.Current.GoToAsync("SettingDetail?key=quantityunit");

    [RelayCommand]
    private Task NavigateToFirstDayAsync() =>
        Shell.Current.GoToAsync("SettingDetail?key=firstday");
}
