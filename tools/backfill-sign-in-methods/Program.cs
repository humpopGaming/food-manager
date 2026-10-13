using FoodManager.Api.Services;

// Writes the `google` sign-in method row for every account that only has the legacy GoogleSubject
// (spec 030). Re-runnable; prints counts only, never a subject or an address.
//
//   dotnet run --project tools/backfill-sign-in-methods -- --backend sqlite --table <path-to-households.db> [--dry-run]
//   dotnet run --project tools/backfill-sign-in-methods -- --backend dynamodb --table <ddb table name> [--service-url <url>] [--dry-run]

static string? Arg(string[] args, string name)
{
    var i = Array.IndexOf(args, name);
    return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
}

var backend = Arg(args, "--backend")?.ToLowerInvariant();
var table = Arg(args, "--table");
var dryRun = args.Contains("--dry-run");

if (backend is not ("sqlite" or "dynamodb") || string.IsNullOrWhiteSpace(table))
{
    Console.Error.WriteLine("usage: --backend sqlite|dynamodb --table <db path | table name> [--service-url <url>] [--dry-run]");
    return 2;
}

BackfillReport report;
if (backend == "sqlite")
{
    report = await SignInMethodBackfill.RunAsync(
        LegacyGoogleAccounts.ReadSqliteAsync(table), new SqliteSignInMethodRepository(table), dryRun);
}
else
{
    var provider = new DynamoDbClientProvider(table, Arg(args, "--service-url"));
    report = await SignInMethodBackfill.RunAsync(
        LegacyGoogleAccounts.ReadDynamoDbAsync(provider), new DynamoDbSignInMethodRepository(provider), dryRun);
}

Console.WriteLine(report);
return 0;
