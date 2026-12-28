# Improving Categorisation from the quality data

Spec: `specs/033-categorisation-quality-data-richer/`. The report is read-only.

## Run the report

Dev or prod (needs AWS credentials with `dynamodb:Query` on the quality table):

```powershell
./deploy/monitoring/categorisation-report.ps1 -Env dev -Days 30 -OutFile $env:TEMP\cat-report.json -CsvOut $env:TEMP\cat-names.csv
```

```powershell
./deploy/monitoring/categorisation-report.ps1 -Env prod -Days 90 -OutFile $env:TEMP\cat-report-prod.json -CsvOut $env:TEMP\cat-names-prod.csv
```

A local API running in Development:

```powershell
./deploy/monitoring/categorisation-report.ps1 -Env local -Days 2 -OutFile $env:TEMP\cat-report-local.json
```

It prints every section, writes it all as JSON (`-OutFile`) and, if asked, the shared names as CSV
(`-CsvOut`). Shared names are text people typed: treat them as data, keep the files off shared
drives, and delete them when you are done (the server drops them after 90 days; your copies don't
expire by themselves).

## What each section means

| Section | Meaning |
|---|---|
| Totals | `accepted` (left where Categorisation put it), `corrected` (moved inside the window), `notSure` (left Uncategorised), `lateCorrection` (moved or filed afterwards). `acceptedRate` = accepted / (accepted + corrected + notSure). |
| By confidence | The same counts split by similarity: low below 0.55, medium below 0.75, high from 0.75. |
| Wrong suggestions by source | Which of the three sources (the user's `correction`, the `seed` dictionary, the `category_name`) won when the suggestion was wrong. |
| Corrected away from / to | Default Category keys Items are moved out of and into. A user's own Categories appear only as `custom`. |
| Not sure, nearest Category | The Category a not-sure Item came closest to. Compare it with where such Items are then filed: the same Category means Categorisation was right but not confident enough. |
| Not sure, then filed under | Where Items end up after Categorisation gave up on them. |
| By model and seed version | Accepted rate per shipped model and seed dictionary, to see whether a change helped. |
| Shared names | From users who turned on "Help improve categorisation": each exact name with what happened, how many records and how many sender-days. |

A version of `unknown` means the model or the seed dictionary did not load on that phone, so Items
were left Uncategorised (source `none`). That is a fault to look up in the error reports, not a gap in
the dictionary.

**Sender-days** counts one sender on one day. The sender is a hash whose salt changes daily, so the
same person on five days counts five times, and five people on one day also count five. A name at 5
or more is marked `seenWidely`; below that it may be one person's habit.

**Early figures are hints, not findings.** With a few testers, a handful of records can swing any
rate. Act on patterns that repeat across versions or reach `seenWidely`.

## Pattern, then action

| Pattern in the report | Likely cause | Action |
|---|---|---|
| Corrections on **high**-confidence suggestions | A wrong seed entry | Find the name in `tools/categorization/seed_grocery_items.json` and fix its label. |
| Many not-sure Items later filed into **one** Category | Threshold too high, or missing seed words | Add the names to the seed dictionary first; only then consider `kConfidenceThreshold` in `lib/services/category_matcher.dart`. |
| Wrong suggestions mostly from **category_name** | The Category name pulls too hard | Lower `kCategoryNameWeight`, or add seed words so the seed source wins. |
| Wrong across **all** sources | The model does not understand these words | Evaluate another model (`tools/categorization/README.md`). |

## Before any fix ships

Every change to the seed dictionary, a weight, a threshold or the model must pass the accuracy gate
on the emulator:

```powershell
Set-Location src\FoodManager.Flutter; flutter test --flavor dev integration_test/categorization_accuracy_test.dart
```

After editing the seed dictionary or the model, regenerate the derived assets in the same commit
(`tools/categorization/README.md`); that also updates the version fingerprints the report groups by.
