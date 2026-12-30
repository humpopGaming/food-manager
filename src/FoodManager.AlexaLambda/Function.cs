using Alexa.NET;
using Alexa.NET.Request;
using Alexa.NET.Response;
using Amazon.Lambda.Core;
using FoodManager.Api.Controllers;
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
    private readonly IDynamoDbErrorEventRepository? _errorRepository;

    public Function()
    {
        var tableName = Environment.GetEnvironmentVariable("DYNAMODB_TABLE_NAME")
            ?? throw new InvalidOperationException("DYNAMODB_TABLE_NAME is not set (no default — a fallback could point one environment at another's table).");
        var serviceUrl = Environment.GetEnvironmentVariable("DYNAMODB_SERVICE_URL"); // unset in prod; DynamoDB Local override for local testing
        var provider = new DynamoDbClientProvider(tableName, serviceUrl);

        // Same errors table as FoodManager.Api (spec 018 FR-001) — this Lambda has no DI
        // container/Program.cs, so it can't share CompositeTelemetryEventSink; it writes directly
        // instead. Optional: unset DYNAMODB_ERRORS_TABLE_NAME degrades to CloudWatch-only logging
        // (LogFailure below), same as FoodManager.Api's own opt-in behaviour.
        var errorsTableName = Environment.GetEnvironmentVariable("DYNAMODB_ERRORS_TABLE_NAME");
        _errorRepository = string.IsNullOrEmpty(errorsTableName)
            ? null
            : new DynamoDbErrorEventRepository(new DynamoDbClientProvider(errorsTableName, serviceUrl));

        _controller = new AlexaController(
            new DynamoDbHouseholdShoppingDataFactory(provider),
            new DynamoDbUserAccountRepository(provider, new DynamoDbSignInMethodRepository(provider)),
            new DynamoDbAlexaOAuthTokenRepository(provider));
    }

    /// <summary>Run during startup, before the first request: see <see cref="AlexaWarmUp"/>.</summary>
    public Task WarmUpAsync() => AlexaWarmUp.RunAsync(_controller, WarmUpBudget, Console.WriteLine);

    // AWS allows startup 10 s in total; a normal warm-up takes a fraction of this.
    private static readonly TimeSpan WarmUpBudget = TimeSpan.FromSeconds(4);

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
            await LogFailureAsync(context, "AlexaLambda.FunctionHandler", ex.GetType().FullName, ex.Message, ex.StackTrace);
            return ResponseBuilder.Tell("Sorry, something went wrong. Please try again.");
        }

        switch (result)
        {
            case OkObjectResult { Value: SkillResponse response }:
                return response;
            default:
                await LogFailureAsync(context, "AlexaLambda.FunctionHandler", result.GetType().Name,
                    "Controller returned a non-skill-response result.", null);
                return ResponseBuilder.Tell("Sorry, something went wrong. Please try again.");
        }
    }

    private static readonly TimeSpan DynamoWriteBudget = TimeSpan.FromSeconds(2);

    private async Task LogFailureAsync(ILambdaContext context, string source, string? exceptionType, string message, string? stackTrace)
    {
        var payload = System.Text.Json.JsonSerializer.Serialize(new
        {
            @event = "logged-event",
            type = "server-error",
            source,
            payload = new { message, exceptionType, stackTrace },
        });
        context.Logger.LogError($"logged-event origin=server {payload}");

        if (_errorRepository is null) return;
        try
        {
            var hash = SignatureHasher.Compute(exceptionType ?? "UnknownError", stackTrace ?? string.Empty);
            var occurredAt = DateTimeOffset.UtcNow;
            var id = Guid.NewGuid();
            var stackFrames = string.IsNullOrWhiteSpace(stackTrace)
                ? Array.Empty<string>()
                : stackTrace.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

            // Awaited (not fire-and-forget): Lambda can freeze/discard the execution environment
            // as soon as the handler returns, so an unawaited task here could silently never
            // complete. Bounded by DynamoWriteBudget so a slow/unreachable table can't eat into
            // Alexa's 8-second response deadline — FR-004, telemetry must never block the request.
            var writes = Task.WhenAll(
                _errorRepository.PutRawEventAsync(hash, id, source, exceptionType ?? "UnknownError", message, stackFrames, null, "alexa-lambda", occurredAt),
                _errorRepository.IncrementSignatureAsync(hash, exceptionType ?? "UnknownError", SignatureHasher.NormaliseTopFrames(stackTrace ?? string.Empty), occurredAt));
            await Task.WhenAny(writes, Task.Delay(DynamoWriteBudget));
        }
        catch
        {
            // Telemetry must never break the Alexa response path.
        }
    }
}
