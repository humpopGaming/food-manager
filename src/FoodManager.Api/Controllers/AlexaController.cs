using Alexa.NET;
using Alexa.NET.Request;
using Alexa.NET.Request.Type;
using Alexa.NET.Response;
using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;

namespace FoodManager.Api.Controllers;

[ApiController]
[Route("api/alexa")]
public class AlexaController : ControllerBase
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IShoppingListRepository _repository;
    private readonly IAiCategorizationService _categorizationService;
    private readonly ICategoryRepository _categoryRepository;
    private readonly IHubContext<ShoppingHub> _hubContext;

    public AlexaController(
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
    public async Task<IActionResult> Post([FromBody] SkillRequest skillRequest)
    {
        if (skillRequest?.Request is not IntentRequest intentRequest)
            return Ok(BuildSpeechResponse("Welcome to your shopping list."));

        if (!AlexaRequestValidator.IsTimestampValid(intentRequest.Timestamp))
            return Ok(BuildSpeechResponse("Sorry, this request has expired. Please try again."));

        return intentRequest.Intent.Name switch
        {
            "AddItemIntent"    => await HandleAddItemAsync(intentRequest),
            "EditItemIntent"   => await HandleEditItemAsync(intentRequest),
            "DeleteItemIntent" => await HandleDeleteItemAsync(intentRequest),
            _                  => Ok(BuildSpeechResponse("Sorry, I didn't understand that. You can say add, change, or remove an item."))
        };
    }

    private async Task<IActionResult> HandleAddItemAsync(IntentRequest intentRequest)
    {
        var itemName = GetSlotValue(intentRequest, "item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(BuildSpeechResponse("I didn't catch the item name. Please try again."));

        var (item, categoryName) = await CreateItemAsync(itemName, intentRequest);
        var added = await _repository.AddAsync(item);
        await BroadcastItemAddedAsync(added, categoryName);

        return Ok(BuildSpeechResponse($"I've added {itemName} to your shopping list."));
    }

    private async Task<IActionResult> HandleEditItemAsync(IntentRequest intentRequest)
    {
        var oldName = GetSlotValue(intentRequest, "item");
        var newName = GetSlotValue(intentRequest, "newItem") ?? oldName;

        if (string.IsNullOrWhiteSpace(oldName))
            return Ok(BuildSpeechResponse("I didn't catch which item to change. Please try again."));

        var all = await _repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(oldName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(BuildSpeechResponse($"I couldn't find {oldName} on your shopping list."));

        var categoryName = await _categorizationService.SuggestCategoryAsync(newName ?? oldName);
        var category = await _categoryRepository.GetByNameAsync(categoryName);

        var quantityStr = GetSlotValue(intentRequest, "quantity");
        var unit = GetSlotValue(intentRequest, "unit");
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
        var dto = ToDto(saved, categoryName);
        await ShoppingHub.NotifyItemUpdated(_hubContext, dto);

        return Ok(BuildSpeechResponse($"I've updated {oldName} on your shopping list."));
    }

    private async Task<IActionResult> HandleDeleteItemAsync(IntentRequest intentRequest)
    {
        var itemName = GetSlotValue(intentRequest, "item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(BuildSpeechResponse("I didn't catch which item to remove. Please try again."));

        var all = await _repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(itemName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(BuildSpeechResponse($"I couldn't find {itemName} on your shopping list."));

        await _repository.DeleteAsync(existing.Id);
        await ShoppingHub.NotifyItemDeleted(_hubContext, existing.Id);

        return Ok(BuildSpeechResponse($"I've removed {itemName} from your shopping list."));
    }

    private async Task<(ShoppingItem Item, string CategoryName)> CreateItemAsync(
        string itemName, IntentRequest intentRequest)
    {
        var categoryName = await _categorizationService.SuggestCategoryAsync(itemName);
        var category = await _categoryRepository.GetByNameAsync(categoryName);

        decimal? quantity = null;
        if (decimal.TryParse(GetSlotValue(intentRequest, "quantity"), out var qty))
            quantity = qty;

        var item = new ShoppingItem
        {
            Id = Guid.NewGuid(),
            Name = itemName,
            Quantity = quantity,
            Unit = GetSlotValue(intentRequest, "unit"),
            CategoryId = category?.Id ?? UncategorizedId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        return (item, categoryName);
    }

    private async Task BroadcastItemAddedAsync(ShoppingItem item, string categoryName)
    {
        var dto = ToDto(item, categoryName);
        await ShoppingHub.NotifyItemAdded(_hubContext, dto);
    }

    private static ShoppingItemDto ToDto(ShoppingItem item, string categoryName) =>
        new(item.Id, item.Name, item.Quantity, item.Unit,
            item.CategoryId, categoryName, item.Source.ToString(),
            item.IsPurchased, item.CreatedAt, item.UpdatedAt);

    private static string? GetSlotValue(IntentRequest request, string slotName)
    {
        if (request.Intent.Slots is null) return null;
        return request.Intent.Slots.TryGetValue(slotName, out var slot)
            ? slot?.Value
            : null;
    }

    private static SkillResponse BuildSpeechResponse(string text, bool endSession = true) =>
        new()
        {
            Version = "1.0",
            Response = new ResponseBody
            {
                OutputSpeech = new PlainTextOutputSpeech { Text = text },
                ShouldEndSession = endSession
            }
        };
}
