using FoodManager.Api.Hubs;
using FoodManager.Api.Services;

var builder = WebApplication.CreateBuilder(args);

// ── Services ──────────────────────────────────────────────────────────────────

builder.Services.AddControllers().AddNewtonsoftJson();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddSignalR();
builder.Services.AddScoped<FoodManager.Api.Controllers.GoogleWebhookAuthFilter>();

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
builder.Services.AddSingleton<IEventRepository>(_ => new JsonEventRepository(dataDir));
builder.Services.AddSingleton<ServerErrorEventLogger>();

// ── Pipeline ──────────────────────────────────────────────────────────────────

var app = builder.Build();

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
