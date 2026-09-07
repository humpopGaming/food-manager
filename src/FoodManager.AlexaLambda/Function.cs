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
        var tableName = Environment.GetEnvironmentVariable("DYNAMODB_TABLE_NAME") ?? "ddb-foodmgr-core-prod-euw1";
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
        var result = await _controller.Post(skillRequest);
        return result switch
        {
            OkObjectResult { Value: SkillResponse response } => response,
            _ => ResponseBuilder.Tell("Sorry, something went wrong. Please try again."),
        };
    }
}
