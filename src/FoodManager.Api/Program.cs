using FoodManager.Api.Services;
using Microsoft.Extensions.DependencyInjection.Extensions;

var builder = WebApplication.CreateBuilder(args);

// AWS Lambda hosting (spec 013 migration) — a no-op everywhter except inside the actual Lambda
// runtime (detected via the AWS_LAMBDA_FUNCTION_NAME env var Lambda sets automatically), where it
// swaps Kestrel's own request pipeline for one fed by API Gateway HTTP API events instead. This is
// the AWS-documented pattern for minimal-hosting-model apps: the SAME Program.cs runs unchanged
// under `dotnet run`/Kestrel locally and under API Gateway/Lambda in production — no separate
// Startup class or duplicated service registration (design doc §4 "[Layer 1]").
builder.Services.AddAWSLambdaHosting(Microsoft.Extensions.DependencyInjection.LambdaEventSource.HttpApi);

// AWS Secrets Manager (spec 013 T47) — folds the Google/Alexa OAuth client secrets into
// configuration when running on Lambda (infra/lambda.tf sets Secrets__GoogleOAuthSecretId /
// Secrets__AlexaOAuthSecretId). A no-op locally/in CI where those keys are unset.
builder.AddAwsOAuthSecrets();

// Explicit URLs only for local dev (no launchSettings.json in this project) — https uses
// the local ASP.NET Core dev cert (`dotnet dev-certs https --trust`), picked up automatically
// by Kestrel since no certificate is configured explicitly. In Production (AWS Lambda behind
// API Gateway) no dev cert exists and Kestrel isn't bound directly, so this must NOT run there.
// An explicit ASPNETCORE_URLS wins (deploy/test-all.ps1 runs a second copy on a free port).
if (builder.Environment.IsDevelopment() && string.IsNullOrEmpty(builder.Configuration["urls"]))
{
    builder.WebHost.UseUrls("http://localhost:5000", "https://localhost:5001");
}

// ── Services ──────────────────────────────────────────────────────────────────

// camelCase to match contracts/household-invites-api.md and household-sync-api.md, and the
// Flutter client's JSON parsing — Newtonsoft's own default is PascalCase, unlike
// System.Text.Json's built-in MVC formatter.
// AddControllersAsServices() is required for OAuthController's explicit DI registration
// below (`builder.Services.AddScoped<OAuthController>(...)`) to actually take effect —
// without it, MVC's default controller activator ignores that registration and falls back
// to its own constructor-injection, which can't resolve OAuthController's bare `string` params.
builder.Services.AddControllers().AddControllersAsServices().AddNewtonsoftJson(options =>
    options.SerializerSettings.ContractResolver = new Newtonsoft.Json.Serialization.CamelCasePropertyNamesContractResolver());
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddScoped<FoodManager.Api.Controllers.GoogleWebhookAuthFilter>();

// Logged events (server exceptions + POST /events) fan out to every registered sink (spec 018
// FR-001): CloudWatch Logs (always — infra/monitoring.tf metric-filters and alarms on it) and,
// when Storage:DynamoDbErrorsTableName is configured, the dedicated DynamoDB error table
// (contracts/error-table.md). The DynamoDB sink is opt-in via config, not tied to
// Storage:Backend, so `dotnet run` without AWS credentials/DynamoDB Local still works
// unchanged (matching the existing Storage:Backend=Local default's philosophy) — it simply runs
// CloudWatch-only until that setting is provided.
builder.Services.AddSingleton<CloudWatchLogEventSink>();
var errorsTableName = builder.Configuration["Storage:DynamoDbErrorsTableName"];
if (!string.IsNullOrEmpty(errorsTableName))
{
    var errorsServiceUrl = builder.Configuration["Storage:DynamoDbServiceUrl"];
    // Deliberately NOT registered as a DynamoDbClientProvider singleton: the core-table backend
    // below (if DynamoDb) also registers one of that exact type, and DI resolves only the LAST
    // registration for a non-enumerable type — a second registration would silently steal every
    // core-table repository's client. Constructed inline and captured in this closure instead.
    var errorsProvider = new DynamoDbClientProvider(errorsTableName, errorsServiceUrl);
    builder.Services.AddSingleton<IDynamoDbErrorEventRepository>(_ => new DynamoDbErrorEventRepository(errorsProvider));
    builder.Services.AddSingleton<DynamoDbErrorEventSink>();
    builder.Services.AddSingleton<ITelemetryEventSink>(sp => new CompositeTelemetryEventSink(
    [
        sp.GetRequiredService<CloudWatchLogEventSink>(),
        sp.GetRequiredService<DynamoDbErrorEventSink>(),
    ]));
}
else
{
    builder.Services.AddSingleton<ITelemetryEventSink>(sp => sp.GetRequiredService<CloudWatchLogEventSink>());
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

// Data directory: next to the executable by default (local dev), or DataStore:BasePath if
// configured — a persistent, writable path outside wwwroot, since wwwroot is replaced on every
// deploy. Only used by the Json*/Sqlite* backends; production uses DynamoDB.
// Seed files always come from the deployed package's own Data/seed folder, regardless of where
// the writable dataDir points.
var seedSourceDir = Path.Combine(AppContext.BaseDirectory, "Data");
var dataDir = builder.Configuration["DataStore:BasePath"] is { Length: > 0 } configuredBasePath
    ? configuredBasePath
    : seedSourceDir;
if (!Directory.Exists(dataDir))
{
    Directory.CreateDirectory(dataDir);

    // Seed from seed/ if runtime files don't exist
    var seedDir = Path.Combine(seedSourceDir, "seed");
    foreach (var seedFile in Directory.EnumerateFiles(seedDir, "*.json"))
    {
        var dest = Path.Combine(dataDir, Path.GetFileName(seedFile));
        if (!File.Exists(dest))
            File.Copy(seedFile, dest);
    }
}

// Categorisation quality data (spec 033): its own table with its own retention, never the error
// pipeline. JSON file when no table is configured, so `dotnet run` needs no AWS.
var categorisationTableName = builder.Configuration["Storage:DynamoDbCategorisationTableName"];
if (!string.IsNullOrEmpty(categorisationTableName))
{
    // Constructed inline for the same reason as the errors table's provider above.
    var categorisationProvider = new DynamoDbClientProvider(categorisationTableName, builder.Configuration["Storage:DynamoDbServiceUrl"]);
    builder.Services.AddSingleton<ICategorisationQualityRepository>(_ => new DynamoDbCategorisationQualityRepository(categorisationProvider));
}
else
{
    builder.Services.AddSingleton<ICategorisationQualityRepository>(_ => new JsonCategorisationQualityRepository(dataDir));
}
builder.Services.AddSingleton(CategorisationQualityOptions.FromConfiguration(builder.Configuration));

builder.Services.AddSingleton<ServerErrorEventLogger>();
builder.Services.AddSingleton<IGoogleIdentityService>(_ => new GoogleIdentityService(
    builder.Configuration["GoogleSignIn:ClientId"] ?? string.Empty,
    builder.Configuration["GoogleSignIn:ClientSecret"] ?? string.Empty));

// Storage backend: "DynamoDb" (spec 013 — AWS migration) or "Local" (JSON files + SQLite,
// the pre-migration stack). Defaults to Local so `dotnet run` without AWS credentials/DynamoDB
// Local still works for anyone iterating on non-storage-layer code; set Storage:Backend to
// "DynamoDb" (and Storage:DynamoDbTableName / Storage:DynamoDbServiceUrl for local endpoint
// overrides, e.g. DynamoDB Local at http://localhost:8000) to run against DynamoDB.
var storageBackend = builder.Configuration["Storage:Backend"] ?? "Local";
if (string.Equals(storageBackend, "DynamoDb", StringComparison.OrdinalIgnoreCase))
{
    var tableName = builder.Configuration["Storage:DynamoDbTableName"]
        ?? throw new InvalidOperationException("Storage:DynamoDbTableName must be set when Storage:Backend is DynamoDb (no default — a fallback could point one environment at another's table).");
    var serviceUrl = builder.Configuration["Storage:DynamoDbServiceUrl"]; // e.g. http://localhost:8000 for DynamoDB Local
    builder.Services.AddSingleton(new DynamoDbClientProvider(tableName, serviceUrl));

    builder.Services.AddSingleton<IHouseholdShoppingDataFactory>(sp => new DynamoDbHouseholdShoppingDataFactory(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IHouseholdRepository>(sp => new DynamoDbHouseholdRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IMembershipRepository>(sp => new DynamoDbMembershipRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IInviteRepository>(sp => new DynamoDbInviteRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IDeviceSecretRepository>(sp => new DynamoDbDeviceSecretRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    // One sign-in method store: the account repository and every other caller share this instance.
    builder.Services.AddSingleton(sp => new DynamoDbSignInMethodRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<ISignInMethodRepository>(sp => sp.GetRequiredService<DynamoDbSignInMethodRepository>());
    builder.Services.AddSingleton<IUserAccountRepository>(sp => new DynamoDbUserAccountRepository(
        sp.GetRequiredService<DynamoDbClientProvider>(), sp.GetRequiredService<DynamoDbSignInMethodRepository>()));
    builder.Services.AddSingleton<IAlexaOAuthTokenRepository>(sp => new DynamoDbAlexaOAuthTokenRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IAuthorizationCodeRepository>(sp => new DynamoDbAuthorizationCodeRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IPendingAuthorizationRepository>(sp => new DynamoDbPendingAuthorizationRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IAppSessionTokenRepository>(sp => new DynamoDbAppSessionTokenRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IEmailCodeRepository>(sp => new DynamoDbEmailCodeRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IWebAuthRepository>(sp => new DynamoDbWebAuthRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IRecipeRepository>(sp => new DynamoDbRecipeRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
    builder.Services.AddSingleton<IPlannerRepository>(sp => new DynamoDbPlannerRepository(sp.GetRequiredService<DynamoDbClientProvider>()));
}
else
{
    builder.Services.AddSingleton<IShoppingListRepository>(_ => new JsonShoppingListRepository(dataDir));
    builder.Services.AddSingleton<ICategoryRepository>(_ => new JsonCategoryRepository(dataDir));
    builder.Services.AddSingleton<IHouseholdShoppingDataFactory>(_ => new HouseholdShoppingDataFactory(dataDir));

    // Sharing metadata (Household/Membership/Invite) + Alexa account linking (spec 007) + the
    // app's session token (spec 012) — small relational tables via sqlite-net-pcl, same
    // households.db file.
    var householdsDbPath = Path.Combine(dataDir, "households.db");
    builder.Services.AddSingleton<IHouseholdRepository>(_ => new SqliteHouseholdRepository(householdsDbPath));
    builder.Services.AddSingleton<IMembershipRepository>(_ => new SqliteMembershipRepository(householdsDbPath));
    builder.Services.AddSingleton<IInviteRepository>(_ => new SqliteInviteRepository(householdsDbPath));
    builder.Services.AddSingleton<IDeviceSecretRepository>(_ => new SqliteDeviceSecretRepository(householdsDbPath));
    // The account repository owns the method store on its connection (one lock for account + method
    // writes); the same instance is what ISignInMethodRepository resolves to.
    builder.Services.AddSingleton(_ => new SqliteUserAccountRepository(householdsDbPath));
    builder.Services.AddSingleton<IUserAccountRepository>(sp => sp.GetRequiredService<SqliteUserAccountRepository>());
    builder.Services.AddSingleton<ISignInMethodRepository>(sp => sp.GetRequiredService<SqliteUserAccountRepository>().SignInMethods);
    builder.Services.AddSingleton<IAlexaOAuthTokenRepository>(_ => new SqliteAlexaOAuthTokenRepository(householdsDbPath));
    builder.Services.AddSingleton<IAuthorizationCodeRepository>(_ => new SqliteAuthorizationCodeRepository(householdsDbPath));
    // Transient redirect-chain hand-off only — no durable value once the flow ends, so a
    // process-memory store is fine for the single-process Local backend (unlike DynamoDb/Lambda).
    builder.Services.AddSingleton<IPendingAuthorizationRepository, InMemoryPendingAuthorizationRepository>();
    builder.Services.AddSingleton<IAppSessionTokenRepository>(_ => new SqliteAppSessionTokenRepository(householdsDbPath));
    builder.Services.AddSingleton<IEmailCodeRepository>(_ => new SqliteEmailCodeRepository(householdsDbPath));
    builder.Services.AddSingleton<IWebAuthRepository>(_ => new SqliteWebAuthRepository(householdsDbPath));
    builder.Services.AddSingleton<IRecipeRepository>(_ => new SqliteRecipeRepository(householdsDbPath));
    builder.Services.AddSingleton<IPlannerRepository>(_ => new SqlitePlannerRepository(householdsDbPath));
}

// Email one-time-code sign-in (spec 030). SES in every deployed environment; the in-memory
// DevCodeSink only when running in Development and the sender is not forced to "Ses" — it is what
// lets the device suite sign in with no real inbox. A missing HMAC key (or from-address) leaves the
// email method "unavailable" at request time instead of stopping the API from starting, so Alexa
// and the list keep working until the maintainer has provisioned them.
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton(EmailCodeOptions.FromConfiguration(builder.Configuration, builder.Environment.IsDevelopment()));
var useSesSender = !builder.Environment.IsDevelopment()
    || string.Equals(builder.Configuration["EmailCode:Sender"], "Ses", StringComparison.OrdinalIgnoreCase);
if (useSesSender)
{
    builder.Services.AddSingleton<Amazon.SimpleEmailV2.IAmazonSimpleEmailServiceV2>(_ => new Amazon.SimpleEmailV2.AmazonSimpleEmailServiceV2Client());
    builder.Services.AddSingleton<IEmailCodeSender>(sp => new SesEmailCodeSender(
        sp.GetRequiredService<Amazon.SimpleEmailV2.IAmazonSimpleEmailServiceV2>(),
        builder.Configuration["EmailCode:FromAddress"],
        builder.Configuration["EmailCode:SesConfigurationSet"]));
}
else
{
    builder.Services.AddSingleton<DevCodeSink>();
    builder.Services.AddSingleton<IEmailCodeSender>(sp => sp.GetRequiredService<DevCodeSink>());
}
// Microsoft and Amazon sign-in (spec 030): each is "not configured" until the maintainer has
// registered the app and supplied its client id/secret, and then answers 503 provider_unavailable.
builder.Services.AddSingleton(new HttpClient { Timeout = TimeSpan.FromSeconds(15) });
builder.Services.AddSingleton<IWebIdentityProvider>(sp => new MicrosoftIdentityProvider(
    sp.GetRequiredService<HttpClient>(),
    builder.Configuration["Microsoft:ClientId"], builder.Configuration["Microsoft:ClientSecret"]));
builder.Services.AddSingleton<IWebIdentityProvider>(sp => new AmazonIdentityProvider(
    sp.GetRequiredService<HttpClient>(),
    builder.Configuration["Amazon:LwaClientId"], builder.Configuration["Amazon:LwaClientSecret"]));
builder.Services.AddSingleton<EmailCodeService>();
// List sharing: each phone proves its deviceId with a secret (DeviceAuthenticator), and invite
// guessing / list creation are rate limited on the same counters as email sign-in.
builder.Services.AddHttpContextAccessor();
builder.Services.AddSingleton<IDeviceAuthenticator, DeviceAuthenticator>();
builder.Services.AddSingleton(SharingLimits.FromConfiguration(builder.Configuration, builder.Environment.IsDevelopment()));
builder.Services.AddSingleton<SharingLimiter>();
builder.Services.AddSingleton<SignInMethodService>();
builder.Services.AddSingleton<SignInService>();
builder.Services.AddSingleton<AlexaLinkCompletion>();
// Binds an Alexa linking session to the browser that started it. Keyed (via a derived, labelled key)
// from the server-only EmailCode:HmacKey, which every Lambda instance has, so the cookie checks out
// wherever the next step lands. Not the Alexa OAuth client secret: Amazon holds that too. With no
// key (a deployed environment without the secret) the binding fails closed and linking refuses.
builder.Services.AddSingleton(sp => new LinkingSessionBinding(sp.GetRequiredService<EmailCodeOptions>().HmacKey));
builder.Services.AddSingleton<AccountMergeService>();

// OAuthController takes plain config strings alongside its DI services, so it's registered
// explicitly (matching GoogleIdentityService's own config-reading pattern) rather than relying on
// MVC's default constructor-injection controller activation, which can't resolve bare strings.
// Replace (not AddScoped) because AddControllersAsServices() above already TryAddTransient'd a
// broken reflection-based descriptor for this exact type — AddScoped would coexist alongside it
// rather than fixing it, which ValidateOnBuild (Development-only) then correctly flags.
builder.Services.Replace(ServiceDescriptor.Scoped<FoodManager.Api.Controllers.OAuthController, FoodManager.Api.Controllers.OAuthController>(sp => new FoodManager.Api.Controllers.OAuthController(
    sp.GetRequiredService<IUserAccountRepository>(),
    sp.GetRequiredService<IAuthorizationCodeRepository>(),
    sp.GetRequiredService<IPendingAuthorizationRepository>(),
    sp.GetRequiredService<IAlexaOAuthTokenRepository>(),
    sp.GetRequiredService<IGoogleIdentityService>(),
    alexaClientId: builder.Configuration["Alexa:OAuthClientId"] ?? string.Empty,
    alexaClientSecret: builder.Configuration["Alexa:OAuthClientSecret"] ?? string.Empty,
    googleClientId: builder.Configuration["GoogleSignIn:ClientId"] ?? string.Empty,
    serverBaseUrl: builder.Configuration["Server:BaseUrl"] ?? "https://localhost:5001",
    binding: sp.GetRequiredService<LinkingSessionBinding>(),
    logger: sp.GetRequiredService<ILogger<FoodManager.Api.Controllers.OAuthController>>(),
    webProviders: sp.GetServices<IWebIdentityProvider>(),
    emailCodes: sp.GetRequiredService<EmailCodeService>())));

// ── Pipeline ──────────────────────────────────────────────────────────────────

var app = builder.Build();
StartupChecks.LogMissingLinkingKey(app.Logger, app.Services.GetRequiredService<EmailCodeOptions>(), app.Environment.IsDevelopment());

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
    // Browse needs an index to show; the real one comes from the scraper tool, never from here.
    await DevSampleRecipes.SeedIfEmptyAsync(app.Services.GetRequiredService<IRecipeRepository>());
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseCors("MauiPolicy");
app.UseStaticFiles();

// Serve /.well-known/assetlinks.json (Android App Link verification, spec 012) — the default
// UseStaticFiles above skips dot-prefixed paths. It must be reachable as application/json with
// no redirect.
//
// Scoped to exactly that one file rather than the directory: the previous
// `ServeUnknownFileTypes = true` + `DefaultContentType = "application/json"` combination published
// *every* file that ever lands in wwwroot/.well-known — including extensionless or unrecognised
// ones a future change might drop there — and served each as JSON. An allow-list is the right
// default for a directory whose whole purpose is public well-known metadata.
var assetLinksPath = Path.Combine(app.Environment.ContentRootPath, "wwwroot", ".well-known", "assetlinks.json");
if (File.Exists(assetLinksPath))
{
    app.MapGet("/.well-known/assetlinks.json", () => Results.File(assetLinksPath, "application/json"));
}
// Post-deploy smoke test target (spec 013, design doc §9) — the capability that doesn't
// exist today. No auth, no dependencies: a 200 here only proves the Lambda/API Gateway
// wiring itself is alive, not that DynamoDB is reachable (the smoke Lambda's household
// read against a dedicated synthetic household covers that separately).
app.MapGet("/health", () => Results.Ok(new { status = "ok" }));

app.UseAuthorization();
app.MapControllers();

app.Run();

// Required for integration test project access
public partial class Program { }
