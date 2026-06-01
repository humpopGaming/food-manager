using FoodManager.Mobile.Services;
using FoodManager.Mobile.ViewModels;
using Microsoft.Extensions.Logging;

namespace FoodManager.Mobile;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder
            .UseMaui();

#if DEBUG
        builder.Logging.AddDebug();
#endif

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

        // ViewModels
        builder.Services.AddTransient<ShoppingListViewModel>();
        builder.Services.AddTransient<AddEditItemViewModel>();
        builder.Services.AddTransient<CategoryManagementViewModel>();
        builder.Services.AddTransient<SettingsViewModel>();

        // Pages
        builder.Services.AddTransient<Views.ShoppingListPage>();
        builder.Services.AddTransient<Views.AddEditItemPage>();
        builder.Services.AddTransient<Views.CategoryManagementPage>();
        builder.Services.AddTransient<Views.SettingsPage>();

        return builder.Build();
    }
}

