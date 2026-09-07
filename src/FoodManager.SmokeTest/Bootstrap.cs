using Amazon.Lambda.Core;
using Amazon.Lambda.RuntimeSupport;
using Amazon.Lambda.Serialization.SystemTextJson;
using FoodManager.SmokeTest;

// provided.al2023 custom-runtime entrypoint (AWS has no managed dotnet10 runtime). The
// EventBridge scheduled event payload is not inspected by the handler, so it is received
// as a raw JsonElement.
var function = new Function();

Func<System.Text.Json.JsonElement, ILambdaContext, Task> handler =
    (evt, ctx) => function.FunctionHandler(evt, ctx);

await LambdaBootstrapBuilder
    .Create(handler, new DefaultLambdaJsonSerializer())
    .Build()
    .RunAsync();
