using FoodManager.Shared.Dtos;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>Size limits on what shared-list calls store. Text is cut to length rather than refused,
/// so an unusually long item can never get stuck in a phone's sync queue; only the counts that
/// could fill the database are refused.</summary>
public static class SharingInput
{
    public const int MaxListName = 100;
    public const int MaxLabel = 100;
    public const int MaxItemName = 200;
    public const int MaxUnit = 50;
    public const int MaxNote = 1000;
    public const int MaxCategoryName = 100;
    public const int MaxSeedItems = 1000;
    public const int MaxSeedCategories = 200;

    public static string Cut(string value, int max) => value.Length <= max ? value : value[..max];

    public static string? CutOrNull(string? value, int max) => value is null ? null : Cut(value, max);

    /// <summary>Items and categories a new shared list is seeded with, cut to size; null when there
    /// are more than the limits allow.</summary>
    public static (IReadOnlyList<ShoppingItemDto> Items, IReadOnlyList<CategoryDto> Categories)? Seed(
        IReadOnlyList<ShoppingItemDto>? items, IReadOnlyList<CategoryDto>? categories)
    {
        items ??= [];
        categories ??= [];
        if (items.Count > MaxSeedItems || categories.Count > MaxSeedCategories) return null;

        return (
            items.Select(i => i with
            {
                Name = Cut(i.Name ?? string.Empty, MaxItemName),
                Unit = CutOrNull(i.Unit, MaxUnit),
                CategoryName = Cut(i.CategoryName ?? string.Empty, MaxCategoryName),
            }).ToList(),
            categories.Select(c => c with { Name = Cut(c.Name ?? string.Empty, MaxCategoryName) }).ToList());
    }

    /// <summary>The response for a failed <see cref="IDeviceAuthenticator"/> check: 400 for a
    /// malformed device id, 401 for a missing or wrong device secret.</summary>
    public static IActionResult DeviceProblem(ControllerBase controller, DeviceCheck check) => check switch
    {
        DeviceCheck.InvalidDevice => controller.Problem(
            title: "A valid deviceId is required.", statusCode: StatusCodes.Status400BadRequest),
        _ => controller.Problem(
            title: "This device could not be verified.",
            statusCode: StatusCodes.Status401Unauthorized,
            extensions: new Dictionary<string, object?> { ["reason"] = "device-unverified" }),
    };

    public static IActionResult TooMany(ControllerBase controller, string title)
    {
        if (controller.HttpContext is not null) controller.Response.Headers.RetryAfter = "3600";
        return controller.Problem(title: title, statusCode: StatusCodes.Status429TooManyRequests);
    }
}
