namespace FoodManager.Mobile.Services;

public enum AppColorTheme { System, Light, Dark }
public enum CrossOffMode { SingleTap, DoubleTap }
public enum QuantityUnit { Metric, Imperial }

public class AppSettingsService
{
    private const string KeyTheme = "app_theme";
    private const string KeyCrossOff = "cross_off_mode";
    private const string KeyPortrait = "portrait_lock";
    private const string KeyQuantityUnit = "quantity_unit";
    private const string KeyFirstDayOfWeek = "first_day_of_week";

    public AppColorTheme Theme
    {
        get => Enum.TryParse<AppColorTheme>(Preferences.Get(KeyTheme, nameof(AppColorTheme.System)), out var v) ? v : AppColorTheme.System;
        set => Preferences.Set(KeyTheme, value.ToString());
    }

    public CrossOffMode CrossOffMode
    {
        get => Enum.TryParse<CrossOffMode>(Preferences.Get(KeyCrossOff, nameof(CrossOffMode.SingleTap)), out var v) ? v : CrossOffMode.SingleTap;
        set => Preferences.Set(KeyCrossOff, value.ToString());
    }

    public bool PortraitLock
    {
        get => Preferences.Get(KeyPortrait, false);
        set => Preferences.Set(KeyPortrait, value);
    }

    public QuantityUnit QuantityUnit
    {
        get => Enum.TryParse<QuantityUnit>(Preferences.Get(KeyQuantityUnit, nameof(QuantityUnit.Metric)), out var v) ? v : QuantityUnit.Metric;
        set => Preferences.Set(KeyQuantityUnit, value.ToString());
    }

    public DayOfWeek FirstDayOfWeek
    {
        get => Enum.TryParse<DayOfWeek>(Preferences.Get(KeyFirstDayOfWeek, nameof(DayOfWeek.Monday)), out var v) ? v : DayOfWeek.Monday;
        set => Preferences.Set(KeyFirstDayOfWeek, value.ToString());
    }
}
