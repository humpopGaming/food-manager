using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace FoodManager.Api.Controllers;

/// <summary>
/// Action filter that validates the X-Google-Shared-Secret header against
/// the configured GoogleWebhook:SharedSecret value.  Returns 401 for
/// missing or incorrect secrets.
/// </summary>
public sealed class GoogleWebhookAuthFilter : IActionFilter
{
    private const string HeaderName = "X-Google-Shared-Secret";
    private const string ConfigKey = "GoogleWebhook:SharedSecret";

    private readonly IConfiguration _configuration;

    public GoogleWebhookAuthFilter(IConfiguration configuration)
    {
        _configuration = configuration;
    }

    public void OnActionExecuting(ActionExecutingContext context)
    {
        var expected = _configuration[ConfigKey];
        if (string.IsNullOrEmpty(expected))
            return; // Secret not configured — allow through in dev/test mode.

        if (!context.HttpContext.Request.Headers.TryGetValue(HeaderName, out var actual)
            || actual.ToString() != expected)
        {
            context.Result = new UnauthorizedResult();
        }
    }

    public void OnActionExecuted(ActionExecutedContext context) { }
}
