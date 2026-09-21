using Alexa.NET;
using Alexa.NET.Request;
using Alexa.NET.Response;
using Amazon.Lambda.Core;
using FoodManager.Api.Controllers;
using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

// The Lambda serializer is registered in Bootstrap.cs (Newtonsoft-based — required by
// Alexa.NET's model types), not via an assembly attribute.

namespace FoodManager.AlexaLambda;

/// <summary>Direct Lambda-ARN entrypoint for the Alexa skill — deliberately NOT hosted through
/// <c>Amazon.Lambda.AspNetCoreServer</c>/ASP.NET Core (unlike <c>FoodManager.Api</c>'s own Lambda
/// entrypoint), so its cold start stays fast enough to protect Alexa's hard 8-second response
/// timeout (design doc architecture issue 1 / decision 7).
///
/// <para>Reuses <see cref="AlexaController"/> exactly as-is by constructing it directly and
/// calling <see cref="AlexaController.Post"/> — that controller has zero HttpContext coupling
/// (verified: no <c>Request</c>/<c>Response</c>/<c>HttpContext</c> references in its body), so it
/// is a plain, directly-callable class. This is a DRY choice: the AddItemIntent/EditItemIntent/
/// DeleteItemIntent business logic lives in exactly one place, not duplicated for the Lambda-ARN
/// path.</para></summary>
public class Function
{
    private readonly AlexaController _controller;

    public Function()
    {
        var tableName = Environment.GetEnvironmentVariable("DYNAMODB_TABLE_NAME")
            ?? throw new InvalidOperationException("DYNAMODB_TABLE_NAME is not set (no default — a fallback could point one environment at another's table).");
        var serviceUrl = Environment.GetEnvironmentVariable("DYNAMODB_SERVICE_URL"); // unset in prod; DynamoDB Local override for local testing
        var provider = new DynamoDbClientProvider(tableName, serviceUrl);

        _controller = new AlexaController(
            new DynamoDbHouseholdShoppingDataFactory(provider),
            new MockAiCategorizationService(),
            new DynamoDbUserAccountRepository(provider),
            new DynamoDbAlexaOAuthTokenRepository(provider),
            new NoOpHubContext<ShoppingHub>()); // ShoppingHub is unused today (TODOS.md); no real
                                                  // SignalR host runs in this thin Lambda regardless.
    }

    public async Task<SkillResponse> FunctionHandler(SkillRequest skillRequest, ILambdaContext context)
    {
        IActionResult result;
        try
        {
            result = await _controller.Post(skillRequest);
        }
        catch (Exception ex)
        {
            // Logged in the same "logged-event" shape the API's CloudWatchLogEventSink writes, so
            // infra/monitoring.tf's metric filter + alarm cover this Lambda too. The user hears a
            // spoken apology rather than Alexa's generic "there was a problem with the skill".
            LogFailure(context, "AlexaLambda.FunctionHandler", ex.GetType().FullName, ex.Message, ex.StackTrace);
            return ResponseBuilder.Tell("Sorry, something went wrong. Please try again.");
        }

        switch (result)
        {
            case OkObjectResult { Value: SkillResponse response }:
                return response;
            default:
                LogFailure(context, "AlexaLambda.FunctionHandler", result.GetType().Name,
                    "Controller returned a non-skill-response result.", null);
                return ResponseBuilder.Tell("Sorry, something went wrong. Please try again.");
        }
    }

    private static void LogFailure(ILambdaContext context, string source, string? exceptionType, string message, string? stackTrace)
    {
        var payload = System.Text.Json.JsonSerializer.Serialize(new
        {
            @event = "logged-event",
            type = "server-error",
            source,
            payload = new { message, exceptionType, stackTrace },
        });
        context.Logger.LogError($"logged-event origin=server {payload}");
    }
}
