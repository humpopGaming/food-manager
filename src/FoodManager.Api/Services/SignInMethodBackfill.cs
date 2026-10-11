using System.Runtime.CompilerServices;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

/// <summary>A pre-feature account: it has a <c>GoogleSubject</c> and so may lack a
/// <see cref="SignInMethod"/> row.</summary>
public sealed record LegacyGoogleAccount(Guid AccountId, string GoogleSubject, string? Email);

/// <summary>Counts only: the report never carries a subject or an address (FR-022).</summary>
public sealed record BackfillReport(int Scanned, int Written, int AlreadyPresent, bool DryRun)
{
    public override string ToString() =>
        $"{(DryRun ? "DRY RUN: " : string.Empty)}scanned {Scanned} account(s) with a Google subject, " +
        $"written {Written}, already present {AlreadyPresent}.";
}

/// <summary>Writes the <c>google</c> <see cref="SignInMethod"/> row for every account that still
/// only has the legacy <c>GoogleSubject</c> (spec 030, FR-002). Idempotent and re-runnable: the
/// conditional add never moves or duplicates a method. Maintainer-run against dev then prod after
/// deploy via <c>tools/backfill-sign-in-methods</c>; the lazy read-through in
/// <see cref="IUserAccountRepository.GetOrCreateBySignInAsync"/> covers anything missed.</summary>
public static class SignInMethodBackfill
{
    public static async Task<BackfillReport> RunAsync(
        IAsyncEnumerable<LegacyGoogleAccount> accounts, ISignInMethodRepository methods, bool dryRun)
    {
        int scanned = 0, written = 0, present = 0;
        await foreach (var account in accounts)
        {
            scanned++;
            if (await methods.FindAsync(SignInProviders.Google, account.GoogleSubject) is not null)
            {
                present++;
                continue;
            }

            if (!dryRun)
            {
                var result = await methods.TryAddAsync(new SignInMethod
                {
                    Id = Guid.NewGuid(),
                    Provider = SignInProviders.Google,
                    Subject = account.GoogleSubject,
                    UserAccountId = account.AccountId,
                    Email = null, // the legacy address predates the email_verified check: never shown as proved
                    AddedAt = DateTimeOffset.UtcNow,
                });
                if (result.Outcome != AddSignInMethodOutcome.Added)
                {
                    present++;
                    continue;
                }
            }
            written++;
        }
        return new BackfillReport(scanned, written, present, dryRun);
    }
}

public static class LegacyGoogleAccounts
{
    public static async IAsyncEnumerable<LegacyGoogleAccount> ReadSqliteAsync(string dbPath)
    {
        var db = new SQLiteAsyncConnection(dbPath);
        await db.CreateTableAsync<UserAccount>();
        var rows = await db.QueryAsync<UserAccount>(
            "SELECT * FROM UserAccount WHERE GoogleSubject IS NOT NULL AND GoogleSubject <> ''");
        foreach (var row in rows)
            yield return new LegacyGoogleAccount(row.Id, row.GoogleSubject!, row.Email);
    }

    public static async IAsyncEnumerable<LegacyGoogleAccount> ReadDynamoDbAsync(
        DynamoDbClientProvider provider, [EnumeratorCancellation] CancellationToken cancellationToken = default)
    {
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await provider.Client.ScanAsync(new ScanRequest
            {
                TableName = provider.TableName,
                FilterExpression = "begins_with(PK, :user) AND SK = :meta AND attribute_exists(GoogleSubject)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":user"] = new AttributeValue("USER#"),
                    [":meta"] = new AttributeValue("META"),
                },
                ExclusiveStartKey = startKey,
            }, cancellationToken);

            foreach (var item in page.Items)
            {
                var subject = item["GoogleSubject"].S;
                if (string.IsNullOrEmpty(subject)) continue;
                yield return new LegacyGoogleAccount(
                    Guid.Parse(item["Id"].S), subject, item.TryGetValue("Email", out var email) ? email.S : null);
            }

            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
    }
}
