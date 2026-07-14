using CommunityToolkit.Maui;
using FoodManager.Mobile.Services;
using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Services;

namespace FoodManager.Mobile;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder
            .UseMauiApp<App>()
            .UseMauiCommunityToolkit()
            .ConfigureFonts(fonts =>
            {
                fonts.AddFont("JetBrainsMono-Regular.ttf", "JetBrainsMono");
            });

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

        // Uncategorized category Id — matches the seeded entry in categories.json
        var uncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

        builder.Services.AddSingleton<IEmbedder, OnnxEmbedder>();
        builder.Services.AddSingleton<IAiCategorizationService>(sp =>
            new EmbeddingCategorizationService(sp.GetRequiredService<IEmbedder>(), uncategorizedId));

        builder.Services.AddSingleton<ICorrectionService>(_ =>
            new SqliteCorrectionService(
                Path.Combine(FileSystem.AppDataDirectory, "corrections.db")));

        builder.Services.AddSingleton<Services.AppSettingsService>();

        // ViewModels
        builder.Services.AddTransient<ShoppingListViewModel>(sp =>
            new ShoppingListViewModel(
                sp.GetRequiredService<IShoppingListService>(),
                sp.GetRequiredService<ICategoryService>(),
                sp.GetRequiredService<IAiCategorizationService>(),
                sp.GetRequiredService<ICorrectionService>(),
                sp.GetRequiredService<Services.AppSettingsService>()));
        builder.Services.AddTransient<AddEditItemViewModel>();
        builder.Services.AddTransient<CategoryManagementViewModel>(sp =>
            new CategoryManagementViewModel(
                sp.GetRequiredService<ICategoryService>(),
                sp.GetRequiredService<IShoppingListService>()));
        builder.Services.AddTransient<SettingsViewModel>();
        builder.Services.AddTransient<SettingDetailViewModel>();
        builder.Services.AddTransient<EditItemPopupViewModel>();

        // Pages
        builder.Services.AddTransient<Views.ShoppingListPage>();
        builder.Services.AddTransient<Views.AddEditItemPage>();
        builder.Services.AddTransient<Views.CategoryManagementPage>();
        builder.Services.AddTransient<Views.SettingsPage>();
        builder.Services.AddTransient<Views.SettingDetailPage>();

        return builder.Build();
    }
}

