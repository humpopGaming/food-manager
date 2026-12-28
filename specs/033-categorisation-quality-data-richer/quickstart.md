# Quickstart — 033 Categorisation quality data

## Run the device suite

```powershell
# 1. Branch API locally in Development (JSON store; /dev/categorisation/* enabled)
dotnet run --project src/FoodManager.Api --launch-profile https
# 2. Emulator FoodManager_API35 running, then:
cd src/FoodManager.Flutter
flutter test --flavor dev integration_test/categorisation_quality_data_richer_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001
```

Each test starts with `POST /dev/categorisation/reset` and a clean app state, and reads results with `GET /dev/categorisation/export`. Each scenario below is exactly one test in `integration_test/categorisation_quality_data_richer_test.dart`.

## Scenarios

1. **Outcome with details reaches the server** — analytics on (default). Add "milk". Force the observation window to pass (test hook shortens it). Flush. Export shows one `categorisation-outcome` with `outcome=accepted`, `source`, `similarity` (multiple of 0.05), `modelSha`, `seedSha`, `addPath=typed`, `suggestedKey=dairy`, and no name field.
2. **Not sure** — add a nonsense string that scores below threshold (e.g. "qzxv"). It stays Uncategorised. Export shows `outcome=not_sure`, `suggestedKey=uncategorised` and the nearest Category in `nearestKey`.
3. **Correction, including after restart** — add "bread"; move it within the window → `corrected` with `fromKey=bakery`. Add "cheese"; let the window pass (accepted); restart the app (re-pump the app from disk); move "cheese" to another Category → `late_correction` with `fromKey=dairy`. A second move of the same Item records nothing.
4. **Sharing off: no names** — fresh install (toggle off). Move a categorised Item, file a not-sure Item, delete a not-sure Item. Flush. Export `sharedNames` is empty; no outcome payload contains a name.
5. **Sharing on: exact names for all three cases** — turn on "Help improve categorisation". (a) move "Oat Milk 2L" from its suggestion → `corrected` with name exactly `Oat Milk 2L`; (b) add a not-sure Item "Zorbo bar" and file it in Snacks → `not_sure_filed`, `toKey=snacks`; (c) add a not-sure Item "Grandma's pills" and strike it through while Uncategorised → `unfiled`, no `toKey`. Names are byte-for-byte what was typed.
6. **Offline queue** — sharing on; put the app offline (test seam forcing the HTTP client to fail like no connection). Add/move Items. Nothing arrives; no message is shown. Go back online and trigger a flush (resume). All records arrive, once each.
7. **Sharing off purges the queue** — sharing on, offline; create two shared names (they queue). Turn sharing off. Go online, flush. Export has no shared names; outcomes still arrive (analytics on).
8. **Report against the local server** — after scenario-style records exist (outcomes and shared names from this device, plus one shared name from a second sender added with the Development-only `POST /dev/categorisation/seed`), the Dart test asserts that `GET /dev/categorisation/export` (the report's local source) holds them with two distinct sender hashes. The host-side half runs in `deploy/test-all.ps1`, which starts the branch API locally itself: the Pester case "local server" in `deploy/monitoring/CategorisationReport.Tests.ps1` seeds records through `/dev/categorisation/*` (two senders) and runs `categorisation-report.ps1 -Env local` against it and asserts the outcome totals and the shared name listed with `senderDays = 2`. The emulator cannot run PowerShell, so this scenario has a device half and a host half; both must pass.

## Maintainer report

```powershell
./deploy/monitoring/categorisation-report.ps1 -Env dev -Days 30 -OutFile $env:TEMP\cat-report-dev.json
```

See `docs/CATEGORISATION-IMPROVEMENT.md` for reading it and the pattern → action guide.
