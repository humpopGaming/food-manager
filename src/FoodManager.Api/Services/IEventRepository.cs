using System.Text.Json;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public interface IEventRepository
{
    Task<LoggedEvent> AppendAsync(string type, string source, JsonElement payload);
}
