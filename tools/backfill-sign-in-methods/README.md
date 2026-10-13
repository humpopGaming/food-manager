# backfill-sign-in-methods

Spec 030. Writes the `google` sign-in method row for every account that still only has the legacy
`GoogleSubject`, so identity resolves through sign-in methods for everyone. The server also does this
lazily the first time such an account signs in, so this tool is belt and braces, not a hard
dependency. **Maintainer-run**: dev first, then prod, after the deploy that contains spec 030.

Safe to re-run: an existing method is never moved or duplicated. It prints counts only, never a
subject or an email address.

```powershell
# Preview, nothing written
dotnet run --project tools/backfill-sign-in-methods -- --backend dynamodb --table <table name> --dry-run

# Write
dotnet run --project tools/backfill-sign-in-methods -- --backend dynamodb --table <table name>

# Local SQLite (households.db)
dotnet run --project tools/backfill-sign-in-methods -- --backend sqlite --table <path to households.db>
```

DynamoDB uses your own AWS credentials (never run against another environment's table). Use
`--service-url http://localhost:8000` for DynamoDB Local.

One release after the backfill has run on prod, `GoogleSubject` can be removed (see
`RELEASE-CHECKLIST.md`).
