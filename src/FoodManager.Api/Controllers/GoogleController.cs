using FoodManager.Api.Models;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

[ApiController]
[Route("api/google")]
[ServiceFilter(typeof(GoogleWebhookAuthFilter))]
public class GoogleController : ControllerBase
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IShoppingListRepository _repository;

    public GoogleController(IShoppingListRepository repository)
    {
        _repository = repository;
    }

    [HttpPost]
    public async Task<IActionResult> Post([FromBody] GoogleWebhookRequest request)
    {
        var intentName = request?.QueryResult?.Intent?.DisplayName ?? string.Empty;
        var parameters = request?.QueryResult?.Parameters ?? [];

        return intentName switch
        {
            "Add Item"    => await HandleAddItemAsync(parameters),
            "Edit Item"   => await HandleEditItemAsync(parameters),
            "Delete Item" => await HandleDeleteItemAsync(parameters),
            _             => Ok(new GoogleFulfillmentResponse(
                                "Sorry, I didn't understand that. You can say add, change, or remove an item."))
        };
    }

    private async Task<IActionResult> HandleAddItemAsync(Dictionary<string, string?> parameters)
    {
        var itemName = parameters.GetValueOrDefault("item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(new GoogleFulfillmentResponse("I didn't catch the item name. Please try again."));

        decimal? quantity = null;
        if (parameters.TryGetValue("number", out var numStr) &&
            decimal.TryParse(numStr, out var qty))
            quantity = qty;

        var item = new ShoppingItem
        {
            Name = itemName,
            Quantity = quantity,
            Unit = parameters.GetValueOrDefault("unit"),
            // The server never picks a Category for a voice Item: the app does, on-device, when it syncs (#123).
            CategoryId = UncategorizedId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        await _repository.AddAsync(item);

        return Ok(new GoogleFulfillmentResponse($"I've added {itemName} to your shopping list."));
    }

    private async Task<IActionResult> HandleEditItemAsync(Dictionary<string, string?> parameters)
    {
        var oldName = parameters.GetValueOrDefault("item");
        var newName = parameters.GetValueOrDefault("newItem") ?? oldName;

        if (string.IsNullOrWhiteSpace(oldName))
            return Ok(new GoogleFulfillmentResponse("I didn't catch which item to change. Please try again."));

        var all = await _repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(oldName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(new GoogleFulfillmentResponse($"I couldn't find {oldName} on your shopping list."));

        var quantityStr = parameters.GetValueOrDefault("number");
        var unit = parameters.GetValueOrDefault("unit");
        decimal? quantity = decimal.TryParse(quantityStr, out var q) ? q : existing.Quantity;

        var updated = existing with
        {
            Name = newName ?? oldName,
            Quantity = quantity,
            Unit = string.IsNullOrWhiteSpace(unit) ? existing.Unit : unit,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        // A rename is a different Item to categorise; any other change keeps the user's Category.
        if (!existing.Name.Equals(newName, StringComparison.OrdinalIgnoreCase))
            updated = updated with { CategoryId = UncategorizedId, Source = ItemSource.Voice };

        await _repository.UpdateAsync(updated);

        return Ok(new GoogleFulfillmentResponse($"I've updated {oldName} on your shopping list."));
    }

    private async Task<IActionResult> HandleDeleteItemAsync(Dictionary<string, string?> parameters)
    {
        var itemName = parameters.GetValueOrDefault("item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(new GoogleFulfillmentResponse("I didn't catch which item to remove. Please try again."));

        var all = await _repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(itemName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(new GoogleFulfillmentResponse($"I couldn't find {itemName} on your shopping list."));

        await _repository.DeleteAsync(existing.Id);

        return Ok(new GoogleFulfillmentResponse($"I've removed {itemName} from your shopping list."));
    }
}
