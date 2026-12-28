# Contract: `deploy/monitoring/categorisation-report.ps1`

Read-only. Windows PowerShell 5.1 compatible.

```powershell
./deploy/monitoring/categorisation-report.ps1 -Env local|dev|prod [-Days 30] [-ApiBaseUrl https://localhost:5001] -OutFile $env:TEMP\cat-report.json [-CsvOut $env:TEMP\cat-names.csv]
```

- `dev`/`prod`: `aws dynamodb query` per day partition on `ddb-foodmgr-catquality-<env>-euw1` (needs `dynamodb:Query` only). Reading prod is allowed (CLAUDE.md).
- `local`: `GET <ApiBaseUrl>/dev/categorisation/export?days=N` (default `https://localhost:5001`).

## Output JSON (`-OutFile`)

```json
{
  "env": "dev", "from": "...", "to": "...",
  "totals": { "outcomes": 0, "accepted": 0, "corrected": 0, "notSure": 0, "lateCorrection": 0, "acceptedRate": 0.0 },
  "byConfidence": [ { "bucket": "low", "accepted": 0, "corrected": 0, "notSure": 0, "lateCorrection": 0 } ],
  "wrongBySource": [ { "source": "seed", "wrong": 0, "share": 0.0 } ],
  "correctedAwayFrom": [ { "key": "dairy", "count": 0 } ],
  "correctedTo": [ { "key": "frozen", "count": 0 } ],
  "notSureNearest": [ { "key": "bakery", "count": 0 } ],
  "notSureFiledTo": [ { "key": "produce", "count": 0 } ],
  "byVersion": [ { "modelSha": "...", "seedSha": "...", "outcomes": 0, "acceptedRate": 0.0 } ],
  "sharedNames": [ { "name": "...", "outcome": "corrected", "fromKey": "...", "toKey": "...", "records": 0, "senderDays": 0, "seenWidely": false } ]
}
```

- "wrong" = `corrected` + `late_correction`.
- `sharedNames` grouped by exact `name` + `outcome` + `fromKey` + `toKey`, sorted by `senderDays` desc then `records` desc; `seenWidely` = `senderDays >= 5`. Every name is listed (no threshold).
- Console: the same sections as tables; names printed as text only.
- CSV (`-CsvOut`): names starting with `=`, `+`, `-`, `@`, tab or CR are prefixed with `'`; embedded quotes doubled; whole field quoted.
- Exit code 0 on success, non-zero with a plain message when the source cannot be read (no credentials, local API not running).
