using CommunityToolkit.Mvvm.ComponentModel;

namespace FoodManager.Mobile.ViewModels;

public partial class SettingsViewModel : ObservableObject
{
    public string AppVersion { get; } = AppInfo.VersionString;
}
