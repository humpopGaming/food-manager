// One-shot production data migration: reads the live households.db (SQLite) + per-household
// JSON shopping-list/category files and writes them into DynamoDB per
// specs/013-aws-infra-migration/data-model.md's key schema (design doc T9).
//
// Run once, immediately before decommissioning Azure (tasks.md T9 -> T8's cutover), never
// against a live system without a --dry-run pass first and a maintainer's explicit go-ahead —
// this writes real data and is exactly the kind of step the project's risk posture flags for
// confirmation before execution.
//
// This is deliberately a standalone, throwaway ETL script — it duplicates the PK/SK
// construction each DynamoDb*Repository class already encapsulates, rather than depending on
// their production write paths (which mint new ids/codes on Generate/Create, wrong for a raw
// copy that must preserve exactly what's already there). A one-shot migration script
// duplicating key-building logic is a bounded, acceptable DRY exception; the production
// repositories remain the single source of truth for ongoing reads/writes.

using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using SQLite;

var JsonOpts = new JsonSerializerOptions
{
    PropertyNameCaseInsensitive = true,
    Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter() },
};

var dryRun = args.Contains("--dry-run");
var sourceDir = GetArg(args, "--source") ?? throw new ArgumentException("--source <data-dir> is required (the directory containing households.db and households/).");
var tableName = GetArg(args, "--table") ?? "ddb-foodmgr-core-prod-euw1";
var serviceUrl = GetArg(args, "--service-url"); // DynamoDB Local override for a dry run

Console.WriteLine($"Migration {(dryRun ? "DRY RUN" : "LIVE")} — source: {sourceDir}, table: {tableName}{(serviceUrl is null ? "" : $" ({serviceUrl})")}");

var householdsDbPath = Path.Combine(sourceDir, "households.db");
if (!File.Exists(householdsDbPath))
    throw new FileNotFoundException($"households.db not found at {householdsDbPath}");

var db = new SQLiteAsyncConnection(householdsDbPath);

// Each repository normally creates its own table lazily on first use (EnsureInitialisedAsync) —
// a small/young production database may genuinely never have touched some of these (e.g. no
// invite has ever been generated), so create-if-missing here rather than assuming every table
// exists.
await db.CreateTableAsync<Household>();
await db.CreateTableAsync<Membership>();
await db.CreateTableAsync<Invite>();
await db.CreateTableAsync<UserAccount>();
await db.CreateTableAsync<AlexaOAuthToken>();
await db.CreateTableAsync<AuthorizationCode>();
await db.CreateTableAsync<AppSessionToken>();

var config = new AmazonDynamoDBConfig();
if (!string.IsNullOrWhiteSpace(serviceUrl)) config.ServiceURL = serviceUrl;
var dynamo = new AmazonDynamoDBClient(config);

var counts = new Dictionary<string, int>();

// ── Households + their per-household JSON data ──────────────────────────────────
var households = await db.Table<Household>().ToListAsync();
counts["Household"] = households.Count;
foreach (var household in households)
{
    await WriteItemAsync(new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"HOUSEHOLD#{household.Id}"),
        ["SK"] = S("META"),
        ["Id"] = S(household.Id.ToString()),
        ["Name"] = S(household.Name),
        ["OwnerDeviceId"] = S(household.OwnerDeviceId),
        ["CreatedAt"] = S(household.CreatedAt.ToString("O")),
    });

    var householdDir = Path.Combine(sourceDir, "households", household.Id.ToString());
    await MigrateShoppingItemsAsync(householdDir, household.Id);
    await MigrateCategoriesAsync(householdDir, household.Id);
}

// ── Memberships ──────────────────────────────────────────────────────────────────
var memberships = await db.Table<Membership>().ToListAsync();
counts["Membership"] = memberships.Count;
foreach (var m in memberships)
{
    await WriteItemAsync(new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"HOUSEHOLD#{m.HouseholdId}"),
        ["SK"] = S($"MEMBER#{m.DeviceId}"),
        ["Id"] = S(m.Id.ToString()),
        ["HouseholdId"] = S(m.HouseholdId.ToString()),
        ["DeviceId"] = S(m.DeviceId),
        ["Label"] = S(m.Label),
        ["JoinedAt"] = S(m.JoinedAt.ToString("O")),
    });
}

// ── Invites ──────────────────────────────────────────────────────────────────────
var invites = await db.Table<Invite>().ToListAsync();
counts["Invite"] = invites.Count;
foreach (var i in invites)
{
    var item = new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"HOUSEHOLD#{i.HouseholdId}"),
        ["SK"] = S($"INVITE#{i.Code}"),
        ["GSI2PK"] = S($"INVITECODE#{i.Code}"),
        ["Id"] = S(i.Id.ToString()),
        ["HouseholdId"] = S(i.HouseholdId.ToString()),
        ["Code"] = S(i.Code),
        ["CreatedAt"] = S(i.CreatedAt.ToString("O")),
        ["ExpiresAt"] = S(i.ExpiresAt.ToString("O")),
        ["Label"] = S(i.Label),
    };
    if (i.RedeemedAt is DateTimeOffset redeemedAt) item["RedeemedAt"] = S(redeemedAt.ToString("O"));
    if (i.RedeemedByDeviceId is string deviceId) item["RedeemedByDeviceId"] = S(deviceId);
    await WriteItemAsync(item);
}

// ── UserAccounts ─────────────────────────────────────────────────────────────────
var accounts = await db.Table<UserAccount>().ToListAsync();
counts["UserAccount"] = accounts.Count;
foreach (var a in accounts)
{
    var item = new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"USER#{a.Id}"),
        ["SK"] = S("META"),
        ["GSI3PK"] = S($"GOOGLESUB#{a.GoogleSubject}"),
        ["Id"] = S(a.Id.ToString()),
        ["GoogleSubject"] = S(a.GoogleSubject ?? string.Empty),
        ["Email"] = S(a.Email),
        ["Name"] = S(a.Name),
        ["CreatedAt"] = S(a.CreatedAt.ToString("O")),
    };
    if (a.DesignatedHouseholdId is Guid designated) item["DesignatedHouseholdId"] = S(designated.ToString());
    await WriteItemAsync(item);
}

// ── AlexaOAuthTokens ─────────────────────────────────────────────────────────────
var alexaTokens = await db.Table<AlexaOAuthToken>().ToListAsync();
counts["AlexaOAuthToken"] = alexaTokens.Count;
foreach (var t in alexaTokens)
{
    var item = new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"USER#{t.UserAccountId}"),
        ["SK"] = S($"ALEXATOKEN#{t.Id}"),
        ["GSI_AccessTokenHashPK"] = S(t.AccessTokenHash),
        ["GSI_RefreshTokenHashPK"] = S(t.RefreshTokenHash),
        ["Id"] = S(t.Id.ToString()),
        ["UserAccountId"] = S(t.UserAccountId.ToString()),
        ["AccessTokenHash"] = S(t.AccessTokenHash),
        ["RefreshTokenHash"] = S(t.RefreshTokenHash),
        ["AccessTokenExpiresAt"] = S(t.AccessTokenExpiresAt.ToString("O")),
        ["CreatedAt"] = S(t.CreatedAt.ToString("O")),
    };
    if (t.RevokedAt is DateTimeOffset revokedAt) item["RevokedAt"] = S(revokedAt.ToString("O"));
    await WriteItemAsync(item);
}

// ── AuthorizationCodes (short-lived — likely none live at migration time, migrated for completeness) ──
var authCodes = await db.Table<AuthorizationCode>().ToListAsync();
counts["AuthorizationCode"] = authCodes.Count;
foreach (var c in authCodes)
{
    var item = new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"AUTHCODE#{c.Code}"),
        ["SK"] = S("META"),
        ["Code"] = S(c.Code),
        ["UserAccountId"] = S(c.UserAccountId.ToString()),
        ["RedirectUri"] = S(c.RedirectUri),
        ["CreatedAt"] = S(c.CreatedAt.ToString("O")),
        ["ExpiresAt"] = S(c.ExpiresAt.ToString("O")),
        ["ExpiresAtEpoch"] = new AttributeValue { N = c.ExpiresAt.ToUnixTimeSeconds().ToString() },
    };
    if (c.RedeemedAt is DateTimeOffset redeemedAt) item["RedeemedAt"] = S(redeemedAt.ToString("O"));
    await WriteItemAsync(item);
}

// ── AppSessionTokens ─────────────────────────────────────────────────────────────
var sessionTokens = await db.Table<AppSessionToken>().ToListAsync();
counts["AppSessionToken"] = sessionTokens.Count;
foreach (var s in sessionTokens)
{
    var item = new Dictionary<string, AttributeValue>
    {
        ["PK"] = S($"USER#{s.UserAccountId}"),
        ["SK"] = S($"SESSIONTOKEN#{s.Id}"),
        ["GSI_TokenHashPK"] = S(s.TokenHash),
        ["Id"] = S(s.Id.ToString()),
        ["UserAccountId"] = S(s.UserAccountId.ToString()),
        ["TokenHash"] = S(s.TokenHash),
        ["CreatedAt"] = S(s.CreatedAt.ToString("O")),
        ["LastSeenAt"] = S(s.LastSeenAt.ToString("O")),
    };
    if (s.DeviceId is string deviceId) item["DeviceId"] = S(deviceId);
    if (s.RevokedAt is DateTimeOffset revokedAt) item["RevokedAt"] = S(revokedAt.ToString("O"));
    await WriteItemAsync(item);
}

Console.WriteLine();
Console.WriteLine("── Row counts (verify against source before trusting this migration) ──");
foreach (var (entity, count) in counts)
    Console.WriteLine($"{entity,-20} {count}");

if (dryRun)
    Console.WriteLine("\nDRY RUN — no writes were sent to DynamoDB. Re-run without --dry-run once these counts are verified against the source.");

return;

async Task MigrateShoppingItemsAsync(string householdDir, Guid householdId)
{
    var path = Path.Combine(householdDir, "shopping-list.json");
    if (!File.Exists(path)) return;

    var json = await File.ReadAllTextAsync(path);
    var store = JsonSerializer.Deserialize<ShoppingListStoreShape>(json, JsonOpts);
    var items = store?.Items ?? [];
    counts["ShoppingItem"] = counts.GetValueOrDefault("ShoppingItem") + items.Count;

    foreach (var item in items)
    {
        var dict = new Dictionary<string, AttributeValue>
        {
            ["PK"] = S($"HOUSEHOLD#{householdId}"),
            ["SK"] = S($"ITEM#{item.Id}"),
            ["Id"] = S(item.Id.ToString()),
            ["Name"] = S(item.Name),
            ["CategoryId"] = S(item.CategoryId.ToString()),
            ["Source"] = S(item.Source.ToString()),
            ["IsPurchased"] = new AttributeValue { BOOL = item.IsPurchased },
            ["IsStruck"] = new AttributeValue { BOOL = item.IsStruck },
            ["CreatedAt"] = S(item.CreatedAt.ToString("O")),
            ["UpdatedAt"] = S(item.UpdatedAt.ToString("O")),
        };
        if (item.Quantity is decimal qty) dict["Quantity"] = new AttributeValue { N = qty.ToString(System.Globalization.CultureInfo.InvariantCulture) };
        if (item.Unit is not null) dict["Unit"] = S(item.Unit);
        if (item.Note is not null) dict["Note"] = S(item.Note);
        if (item.CheckedAt is DateTimeOffset checkedAt) dict["CheckedAt"] = S(checkedAt.ToString("O"));
        await WriteItemAsync(dict);
    }
}

async Task MigrateCategoriesAsync(string householdDir, Guid householdId)
{
    var path = Path.Combine(householdDir, "categories.json");
    if (!File.Exists(path)) return;

    var json = await File.ReadAllTextAsync(path);
    var store = JsonSerializer.Deserialize<CategoryStoreShape>(json, JsonOpts);
    var categories = store?.Categories ?? [];
    counts["Category"] = counts.GetValueOrDefault("Category") + categories.Count;

    foreach (var c in categories)
    {
        await WriteItemAsync(new Dictionary<string, AttributeValue>
        {
            ["PK"] = S($"HOUSEHOLD#{householdId}"),
            ["SK"] = S($"CATEGORY#{c.Id}"),
            ["Id"] = S(c.Id.ToString()),
            ["Name"] = S(c.Name),
            ["DisplayOrder"] = new AttributeValue { N = c.DisplayOrder.ToString() },
            ["IsSystemDefault"] = new AttributeValue { BOOL = c.IsSystemDefault },
            ["CreatedAt"] = S(c.CreatedAt.ToString("O")),
        });
    }
}

async Task WriteItemAsync(Dictionary<string, AttributeValue> item)
{
    if (dryRun) return;
    await dynamo.PutItemAsync(new PutItemRequest { TableName = tableName, Item = item });
}

static AttributeValue S(string value) => new(value);

static string? GetArg(string[] argv, string name)
{
    var idx = Array.IndexOf(argv, name);
    return idx >= 0 && idx + 1 < argv.Length ? argv[idx + 1] : null;
}

sealed class ShoppingListStoreShape { public List<ShoppingItem> Items { get; set; } = []; }
sealed class CategoryStoreShape { public List<Category>? Categories { get; set; } }
