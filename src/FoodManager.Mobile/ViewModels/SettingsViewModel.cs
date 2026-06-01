using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace FoodManager.Mobile.ViewModels;

public partial class SettingsViewModel : ObservableObject
{
    [ObservableProperty]
    private string _apiBaseUrl = "http://10.0.2.2:5000";

    [ObservableProperty]
    private bool _isAlexaLinked;

    [ObservableProperty]
    private bool _isGoogleHomeLinked;

    [RelayCommand]
    private Task SaveAsync()
    {
        Preferences.Set("ApiBaseUrl", ApiBaseUrl);
        return Task.CompletedTask;
    }
}
