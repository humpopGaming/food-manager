using FoodManager.Api.Hubs;
using FoodManager.Api.Models;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;

namespace FoodManager.Api.Controllers;

[ApiController]
[Route("api/google")]
[ServiceFilter(typeof(GoogleWebhookAuthFilter))]
public class GoogleController : ControllerBase
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IShoppingListRepository _repository;
    private readonly IAiCategorizationService _categorizationService;
    private readonly ICategoryRepository _categoryRepository;
    private readonly IHubContext<ShoppingHub> _hubContext;

    public GoogleController(
        IShoppingListRepository repository,
        IAiCategorizationService categorizationService,
        ICategoryRepository categoryRepository,
        IHubContext<ShoppingHub> hubContext)
    {
        _repository = repository;
        _categorizationService = categorizationService;
        _categoryRepository = categoryRepository;
        _hubContext = hubContext;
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

        var categoryName = await _categorizationService.SuggestCategoryAsync(itemName);
        var category = await _categoryRepository.GetByNameAsync(categoryName);

        decimal? quantity = null;
        if (parameters.TryGetValue("number", out var numStr) &&
            decimal.TryParse(numStr, out var qty))
            quantity = qty;

        var item = new ShoppingItem
        {
            Id = Guid.NewGuid(),
            Name = itemName,
            Quantity = quantity,
            Unit = parameters.GetValueOrDefault("unit"),
            CategoryId = category?.Id ?? UncategorizedId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        var added = await _repository.AddAsync(item);
        var dto = ToDto(added, categoryName);
        await ShoppingHub.NotifyItemAdded(_hubContext, dto);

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

        var categoryName = await _categorizationService.SuggestCategoryAsync(newName ?? oldName);
        var category = await _categoryRepository.GetByNameAsync(categoryName);

        var quantityStr = parameters.GetValueOrDefault("quantity");
        var unit = parameters.GetValueOrDefault("unit");
        decimal? quantity = decimal.TryParse(quantityStr, out var q) ? q : existing.Quantity;

        var updated = existing with
        {
            Name = newName ?? oldName,
            Quantity = quantity,
            Unit = string.IsNullOrWhiteSpace(unit) ? existing.Unit : unit,
            CategoryId = category?.Id ?? UncategorizedId,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        var saved = await _repository.UpdateAsync(updated);
        await ShoppingHub.NotifyItemUpdated(_hubContext, ToDto(saved, categoryName));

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
        await ShoppingHub.NotifyItemDeleted(_hubContext, existing.Id);

        return Ok(new GoogleFulfillmentResponse($"I've removed {itemName} from your shopping list."));
    }

    private static ShoppingItemDto ToDto(ShoppingItem item, string categoryName) =>
        new(item.Id, item.Name, item.Quantity, item.Unit,
            item.CategoryId, categoryName, item.Source.ToString(),
            item.IsPurchased, item.CreatedAt, item.UpdatedAt);
}
