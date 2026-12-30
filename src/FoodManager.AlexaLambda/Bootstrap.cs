using Alexa.NET.Request;
using Alexa.NET.Response;
using Amazon.Lambda.Core;
using Amazon.Lambda.RuntimeSupport;
using Amazon.Lambda.Serialization.Json;
using FoodManager.AlexaLambda;

// provided.al2023 custom-runtime entrypoint (AWS has no managed dotnet10 runtime). The
// Function type below is unchanged — this hands its handler to the Lambda runtime loop.
// One Function instance is constructed once and reused across warm invocations.
//
// Newtonsoft-based JsonSerializer (not SystemTextJson): Alexa.NET's SkillRequest.Request
// is an abstract type whose concrete kind is picked by Newtonsoft converters — it does not
// deserialize under System.Text.Json.
var function = new Function();
await function.WarmUpAsync();

Func<SkillRequest, ILambdaContext, Task<SkillResponse>> handler = function.FunctionHandler;

await LambdaBootstrapBuilder
    .Create(handler, new JsonSerializer())
    .Build()
    .RunAsync();
