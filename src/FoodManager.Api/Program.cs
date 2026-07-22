using FoodManager.Api.Hubs;
using FoodManager.Api.Services;

var builder = WebApplication.CreateBuilder(args);

// Explicit URLs (no launchSettings.json in this project) — https uses the local
// ASP.NET Core dev cert (`dotnet dev-certs https --trust`), picked up automatically
// by Kestrel since no certificate is configured explicitly.
builder.WebHost.UseUrls("http://localhost:5000", "https://localhost:5001");

// ── Services ──────────────────────────────────────────────────────────────────

// camelCase to match contracts/household-invites-api.md and household-sync-api.md, and the
// Flutter client's JSON parsing — Newtonsoft's own default is PascalCase, unlike
// System.Text.Json's built-in MVC formatter.
builder.Services.AddControllers().AddNewtonsoftJson(options =>
    options.SerializerSettings.ContractResolver = new Newtonsoft.Json.Serialization.CamelCasePropertyNamesContractResolver());
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddSignalR();
builder.Services.AddScoped<FoodManager.Api.Controllers.GoogleWebhookAuthFilter>();

// Application Insights — sink for logged events (server exceptions + POST /events).
// AddApplicationInsightsTelemetry() itself throws at host startup when registered
// with no connection string (observed, not documented) — so it's only registered
// when one is actually configured; local dev/CI fall back to a no-op sink instead.
var applicationInsightsConnectionString = builder.Configuration["ApplicationInsights:ConnectionString"];
if (!string.IsNullOrWhiteSpace(applicationInsightsConnectionString))
{
    builder.Services.AddApplicationInsightsTelemetry();
    builder.Services.AddSingleton<ITelemetryEventSink, AppInsightsEventSink>();
}
else
{
    builder.Services.AddSingleton<ITelemetryEventSink, NoOpTelemetryEventSink>();
}

// CORS — allow MAUI Android emulator origins
builder.Services.AddCors(options =>
{
    options.AddPolicy("MauiPolicy", policy =>
        policy
            .SetIsOriginAllowed(_ => true)   // restrict in production
            .AllowAnyHeader()
            .AllowAnyMethod()
            .AllowCredentials());
});

// Data directory next to the executable
var dataDir = Path.Combine(AppContext.BaseDirectory, "Data");
if (!Directory.Exists(dataDir))
{
    Directory.CreateDirectory(dataDir);

    // Seed from seed/ if runtime files don't exist
    var seedDir = Path.Combine(AppContext.BaseDirectory, "Data", "seed");
    foreach (var seedFile in Directory.EnumerateFiles(seedDir, "*.json"))
    {
        var dest = Path.Combine(dataDir, Path.GetFileName(seedFile));
        if (!File.Exists(dest))
            File.Copy(seedFile, dest);
    }
}

builder.Services.AddSingleton<IShoppingListRepository>(_ => new JsonShoppingListRepository(dataDir));
builder.Services.AddSingleton<ICategoryRepository>(_ => new JsonCategoryRepository(dataDir));
builder.Services.AddSingleton<IAiCategorizationService, MockAiCategorizationService>();
builder.Services.AddSingleton<ServerErrorEventLogger>();

// Sharing metadata (Household/Membership/Invite) — small relational tables via the
// existing sqlite-net-pcl pattern (SqliteCorrectionService), not the JSON repos above.
var householdsDbPath = Path.Combine(dataDir, "households.db");
builder.Services.AddSingleton<IHouseholdRepository>(_ => new SqliteHouseholdRepository(householdsDbPath));
builder.Services.AddSingleton<IMembershipRepository>(_ => new SqliteMembershipRepository(householdsDbPath));
builder.Services.AddSingleton<IInviteRepository>(_ => new SqliteInviteRepository(householdsDbPath));
builder.Services.AddSingleton<IHouseholdShoppingDataFactory>(_ => new HouseholdShoppingDataFactory(dataDir));

// ── Pipeline ──────────────────────────────────────────────────────────────────

var app = builder.Build();

// Loud, hard-to-miss signal when telemetry isn't configured — logged events are
// silently dropped (NoOpTelemetryEventSink) rather than the server refusing to
// start, so this warning is the only thing standing between a misconfigured
// deployment and quietly losing all error visibility.
if (string.IsNullOrWhiteSpace(applicationInsightsConnectionString))
{
    app.Logger.LogWarning(
        "ApplicationInsights:ConnectionString is not configured — server-side and client-forwarded " +
        "logged events will be dropped (NoOpTelemetryEventSink), not sent anywhere. This is expected " +
        "for local dev/CI; if this is a real deployment, set the connection string.");
}

// Global error handling — RFC 7807 problem details
app.UseExceptionHandler(errorApp =>
{
    errorApp.Run(async context =>
    {
        var exceptionFeature = context.Features.Get<Microsoft.AspNetCore.Diagnostics.IExceptionHandlerPathFeature>();
        if (exceptionFeature is not null)
        {
            var logger = context.RequestServices.GetRequiredService<ServerErrorEventLogger>();
            var source = exceptionFeature.Endpoint?.DisplayName ?? exceptionFeature.Path;
            await logger.LogAsync(exceptionFeature.Error, source);
        }

        context.Response.StatusCode = StatusCodes.Status500InternalServerError;
        context.Response.ContentType = "application/problem+json";
        var problem = new
        {
            type = "https://tools.ietf.org/html/rfc7807",
            title = "An unexpected error occurred.",
            status = 500,
            traceId = System.Diagnostics.Activity.Current?.Id ?? context.TraceIdentifier
        };
        await context.Response.WriteAsJsonAsync(problem);
    });
});

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseCors("MauiPolicy");
app.UseAuthorization();
app.MapControllers();
app.MapHub<ShoppingHub>("/hubs/shopping");

app.Run();

// Required for integration test project access
public partial class Program { }
