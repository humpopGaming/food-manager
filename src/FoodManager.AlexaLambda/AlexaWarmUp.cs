using System.Globalization;
using System.Text;
using Alexa.NET.Request;
using Alexa.NET.Response;
using Amazon.Lambda.Serialization.Json;
using FoodManager.Api.Controllers;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.AlexaLambda;

/// <summary>
/// One pretend "add bread" request, run while the Lambda is still starting (issue #169). AWS gives
/// that phase more processor than this function's memory size buys, so loading the Alexa models,
/// the DynamoDB client and its connection belongs there and not in the first person's request.
///
/// <para>Its access token matches no account, so it makes one read and changes nothing.</para>
/// </summary>
public static class AlexaWarmUp
{
    public const string AccessToken = "warm-up-not-a-real-token";

    public static async Task RunAsync(AlexaController controller, TimeSpan budget, Action<string> log)
    {
        try
        {
            // On the thread pool so that even a call that blocks is covered by the budget.
            await Task.Run(() => SendAsync(controller)).WaitAsync(budget);
        }
        catch (TimeoutException)
        {
            log($"alexa-warm-up gave up after {budget.TotalSeconds:0.##} s");
        }
        catch (Exception ex)
        {
            // Never fatal: a real request reports the same fault properly.
            log($"alexa-warm-up failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private static async Task SendAsync(AlexaController controller)
    {
        var now = DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture);
        var json = """
            {"version":"1.0",
             "session":{"new":true,"sessionId":"warm-up","user":{"userId":"warm-up","accessToken":"TOKEN"}},
             "request":{"type":"IntentRequest","requestId":"warm-up","locale":"en-GB","timestamp":"NOW",
                        "intent":{"name":"AddItemIntent","slots":{"item":{"name":"item","value":"bread"}}}}}
            """.Replace("TOKEN", AccessToken).Replace("NOW", now);

        // Through the same serializer as the runtime loop, so its converters are loaded too.
        var serializer = new JsonSerializer();
        var request = serializer.Deserialize<SkillRequest>(new MemoryStream(Encoding.UTF8.GetBytes(json)));
        if (await controller.Post(request) is OkObjectResult { Value: SkillResponse response })
            serializer.Serialize(response, new MemoryStream());
    }
}
