using FoodManager.Mobile.Services;
using FoodManager.Mobile.ViewModels;

namespace FoodManager.Mobile;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder
            .UseMauiApp<App>();

        // Services — JsonShoppingListService/JsonCategoryService use injectable file paths (T049/T050/T054)
        builder.Services.AddSingleton<IShoppingListService>(_ =>
            new JsonShoppingListService(
                FileSystem.AppDataDirectory,
                () => FileSystem.OpenAppPackageFileAsync("shopping-list.json")));

        builder.Services.AddSingleton<ICategoryService>(sp =>
            new JsonCategoryService(
                FileSystem.AppDataDirectory,
                () => FileSystem.OpenAppPackageFileAsync("categories.json"),
                sp.GetRequiredService<IShoppingListService>()));

        builder.Services.AddSingleton<IAiCategorizationService, MockAiCategorizationService>();
        builder.Services.AddSingleton<ISignalRService, SignalRService>();
        builder.Services.AddSingleton<Services.AppSettingsService>();

        // ViewModels
        builder.Services.AddTransient<ShoppingListViewModel>(sp =>
            new ShoppingListViewModel(
                sp.GetRequiredService<IShoppingListService>(),
                sp.GetRequiredService<ICategoryService>(),
                sp.GetRequiredService<IAiCategorizationService>(),
                sp.GetRequiredService<ISignalRService>()));
        builder.Services.AddTransient<AddEditItemViewModel>();
        builder.Services.AddTransient<CategoryManagementViewModel>(sp =>
            new CategoryManagementViewModel(
                sp.GetRequiredService<ICategoryService>(),
                sp.GetRequiredService<IShoppingListService>()));
        builder.Services.AddTransient<SettingsViewModel>();
        builder.Services.AddTransient<SettingDetailViewModel>();

        // Pages
        builder.Services.AddTransient<Views.ShoppingListPage>();
        builder.Services.AddTransient<Views.AddEditItemPage>();
        builder.Services.AddTransient<Views.CategoryManagementPage>();
        builder.Services.AddTransient<Views.SettingsPage>();
        builder.Services.AddTransient<Views.SettingDetailPage>();

        return builder.Build();
    }
}

