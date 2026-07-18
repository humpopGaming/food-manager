using System.Text.Json;

namespace FoodManager.Api.Services;

public class ServerErrorEventLogger
{
    private readonly IEventRepository _repository;

    public ServerErrorEventLogger(IEventRepository repository)
    {
        _repository = repository;
    }

    public async Task LogAsync(Exception exception, string source)
    {
        try
        {
            var payload = JsonSerializer.SerializeToElement(new
            {
                message = exception.Message,
                exceptionType = exception.GetType().FullName,
                stackTrace = exception.StackTrace
            });
            await _repository.AppendAsync("server-error", source, payload);
        }
        catch
        {
            // A failure while persisting must never crash the exception-handling pipeline (FR-005).
        }
    }
}
