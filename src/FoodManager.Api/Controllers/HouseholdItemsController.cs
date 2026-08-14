using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;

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

public sealed class DeleteItemRequest
{
    public string? DeviceId { get; set; }
}

/// <summary>Household-scoped mutation endpoints (contracts/household-sync-api.md). Mirrors
/// AlexaController/GoogleController's call pattern into IShoppingListRepository, but reading/writing
/// the per-household file and broadcasting on the household's ShoppingHub group.</summary>
[ApiController]
public class HouseholdItemsController : ControllerBase
{
    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IHouseholdShoppingDataFactory _dataFactory;
    private readonly IHubContext<ShoppingHub> _hubContext;

    public HouseholdItemsController(
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IHouseholdShoppingDataFactory dataFactory,
        IHubContext<ShoppingHub> hubContext)
    {
        _households = households;
        _memberships = memberships;
        _dataFactory = dataFactory;
        _hubContext = hubContext;
    }

    // No snapshot is pushed on ShoppingHub connect/reconnect (contracts/shopping-hub.md predates
    // this endpoint) — a device only ever learns of a change via a live push received while
    // actively connected. This endpoint lets a client reconcile against the household's current,
    // authoritative state on connect/reconnect, recovering changes made by another party (e.g.
    // AlexaController) while this device wasn't connected to hear about them.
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
        await ShoppingHub.NotifyItemAdded(_hubContext, householdId.ToString(), dto);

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
        await ShoppingHub.NotifyItemUpdated(_hubContext, householdId.ToString(), dto);

        return Ok(dto);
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

        await ShoppingHub.NotifyItemDeleted(_hubContext, householdId.ToString(), itemId);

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
