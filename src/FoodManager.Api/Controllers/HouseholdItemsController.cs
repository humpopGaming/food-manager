using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class AddItemRequest
{
    public string? DeviceId { get; set; }
    public Guid Id { get; set; }
    public string Name { get; set; } = string.Empty;
    public decimal? Quantity { get; set; }
    public string? Unit { get; set; }
    public Guid CategoryId { get; set; }
    public string Source { get; set; } = "Manual";
}

public sealed class UpdateItemRequest
{
    public string? DeviceId { get; set; }
    public string Name { get; set; } = string.Empty;
    public decimal? Quantity { get; set; }
    public string? Unit { get; set; }
    public Guid CategoryId { get; set; }
    public string? Note { get; set; }
    public bool IsPurchased { get; set; }
    public bool IsStruck { get; set; }
    public DateTimeOffset? CheckedAt { get; set; }
}

public sealed class CategoriseItemRequest
{
    public string? DeviceId { get; set; }
    public string Name { get; set; } = string.Empty;
    public Guid CategoryId { get; set; }
}

public sealed class DeleteItemRequest
{
    public string? DeviceId { get; set; }
}

/// <summary>Household-scoped mutation endpoints (contracts/household-sync-api.md). Mirrors
/// AlexaController/GoogleController's call pattern into IShoppingListRepository, but reading/writing
/// the per-household file.</summary>
[ApiController]
public class HouseholdItemsController : ControllerBase
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IHouseholdShoppingDataFactory _dataFactory;

    public HouseholdItemsController(
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IHouseholdShoppingDataFactory dataFactory)
    {
        _households = households;
        _memberships = memberships;
        _dataFactory = dataFactory;
    }

    // The client polls this endpoint (page open, periodic timer, app resume, pull-to-refresh —
    // `AppServices.syncListWithServer`) to reconcile against the household's current, authoritative
    // state, recovering changes made by another party (e.g. AlexaController) since its last poll.
    [HttpGet("/households/{householdId}/items")]
    public async Task<IActionResult> GetItems(Guid householdId, [FromQuery] string? deviceId)
    {
        var authError = await AuthorizeAsync(householdId, deviceId);
        if (authError is not null) return authError;

        var shoppingListRepository = _dataFactory.CreateShoppingListRepository(householdId);
        var items = await shoppingListRepository.GetAllAsync();
        var dtos = await ToDtosAsync(householdId, items);

        return Ok(dtos);
    }

    [HttpPost("/households/{householdId}/items")]
    public async Task<IActionResult> AddItem(Guid householdId, [FromBody] AddItemRequest request)
    {
        var authError = await AuthorizeAsync(householdId, request.DeviceId);
        if (authError is not null) return authError;

        var source = Enum.TryParse<ItemSource>(request.Source, ignoreCase: true, out var parsed)
            ? parsed
            : ItemSource.Manual;

        var item = new ShoppingItem
        {
            Id = request.Id,
            Name = request.Name,
            Quantity = request.Quantity,
            Unit = request.Unit,
            CategoryId = request.CategoryId,
            Source = source
        };

        var shoppingListRepository = _dataFactory.CreateShoppingListRepository(householdId);
        var added = await shoppingListRepository.AddWithIdAsync(item);

        var dto = await ToDtoAsync(householdId, added);

        return Created(string.Empty, dto);
    }

    [HttpPut("/households/{householdId}/items/{itemId}")]
    public async Task<IActionResult> UpdateItem(Guid householdId, Guid itemId, [FromBody] UpdateItemRequest request)
    {
        var authError = await AuthorizeAsync(householdId, request.DeviceId);
        if (authError is not null) return authError;

        var item = new ShoppingItem
        {
            Id = itemId,
            Name = request.Name,
            Quantity = request.Quantity,
            Unit = request.Unit,
            CategoryId = request.CategoryId,
            Note = request.Note,
            IsPurchased = request.IsPurchased,
            IsStruck = request.IsStruck,
            CheckedAt = request.CheckedAt
        };

        var shoppingListRepository = _dataFactory.CreateShoppingListRepository(householdId);
        ShoppingItem updated;
        try
        {
            updated = await shoppingListRepository.UpdateAsync(item);
        }
        catch (KeyNotFoundException)
        {
            // Upsert: a concurrent delete already removed this item (or it never existed).
            // Re-create it under the same id — the "a later edit wins over an earlier delete"
            // half of the extended last-write-wins rule (FR-011, research.md §10,
            // Clarifications Q2). AddWithIdAsync always server-assigns fresh timestamps.
            updated = await shoppingListRepository.AddWithIdAsync(item);
        }

        var dto = await ToDtoAsync(householdId, updated);

        return Ok(dto);
    }

    /// <summary>The app's background categorisation of a voice Item (#123). Writes the Category alone,
    /// and only while the Item is still an uncategorised voice Item of that name, so a late or queued
    /// request can't undo a newer change or bring a deleted Item back. Otherwise it does nothing.</summary>
    [HttpPost("/households/{householdId}/items/{itemId}/category")]
    public async Task<IActionResult> CategoriseItem(Guid householdId, Guid itemId, [FromBody] CategoriseItemRequest request)
    {
        var authError = await AuthorizeAsync(householdId, request.DeviceId);
        if (authError is not null) return authError;

        var repository = _dataFactory.CreateShoppingListRepository(householdId);
        var item = (await repository.GetAllAsync()).FirstOrDefault(i => i.Id == itemId);
        if (item is { Source: ItemSource.Voice } && item.CategoryId == UncategorizedId
            && item.Name.Equals(request.Name, StringComparison.OrdinalIgnoreCase))
        {
            try
            {
                await repository.UpdateAsync(item with { CategoryId = request.CategoryId });
            }
            catch (KeyNotFoundException)
            {
                // Deleted since it was read: nothing left to categorise.
            }
        }

        return NoContent();
    }

    [HttpDelete("/households/{householdId}/items/{itemId}")]
    public async Task<IActionResult> DeleteItem(Guid householdId, Guid itemId, [FromBody] DeleteItemRequest request)
    {
        var authError = await AuthorizeAsync(householdId, request.DeviceId);
        if (authError is not null) return authError;

        var shoppingListRepository = _dataFactory.CreateShoppingListRepository(householdId);
        try
        {
            await shoppingListRepository.DeleteAsync(itemId);
        }
        catch (KeyNotFoundException)
        {
            // Unconditionally idempotent: whether the item currently exists, was already
            // deleted, or never existed at all, the end state the client wants — item
            // absent — already holds. Required for at-least-once outbox retry safety
            // (research.md §10, contracts/household-sync-api.md).
        }

        return NoContent();
    }

    private async Task<IActionResult?> AuthorizeAsync(Guid householdId, string? deviceId)
    {
        if (string.IsNullOrWhiteSpace(deviceId))
            return Problem(title: "deviceId is required.", statusCode: StatusCodes.Status400BadRequest);

        var household = await _households.GetByIdAsync(householdId);
        if (household is null)
            return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);

        var isMember = await _memberships.ExistsAsync(householdId, deviceId);
        if (!isMember)
            return Problem(
                title: "Device is not a member of this household.",
                statusCode: StatusCodes.Status403Forbidden);

        return null;
    }

    private async Task<ShoppingItemDto> ToDtoAsync(Guid householdId, ShoppingItem item)
    {
        var categoryRepository = _dataFactory.CreateCategoryRepository(householdId);
        var category = await categoryRepository.GetByIdAsync(item.CategoryId);
        return new ShoppingItemDto(
            item.Id, item.Name, item.Quantity, item.Unit, item.CategoryId,
            category?.Name ?? string.Empty, item.Source.ToString(), item.IsPurchased,
            item.CreatedAt, item.UpdatedAt);
    }

    private async Task<List<ShoppingItemDto>> ToDtosAsync(Guid householdId, IReadOnlyList<ShoppingItem> items)
    {
        var categoryRepository = _dataFactory.CreateCategoryRepository(householdId);
        var categories = await categoryRepository.GetAllAsync();
        var categoryNamesById = categories.ToDictionary(c => c.Id, c => c.Name);

        return items
            .Select(item => new ShoppingItemDto(
                item.Id, item.Name, item.Quantity, item.Unit, item.CategoryId,
                categoryNamesById.GetValueOrDefault(item.CategoryId, string.Empty),
                item.Source.ToString(), item.IsPurchased, item.CreatedAt, item.UpdatedAt))
            .ToList();
    }
}
