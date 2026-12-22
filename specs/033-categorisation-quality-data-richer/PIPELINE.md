# Pipeline — #143 Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | fix — round 1 of 3 |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 143` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #143](https://github.com/humpopGaming/food-manager/issues/143) · [research](market-research.md) · [spec](spec.md) · [plan](plan.md) · [tasks](tasks.md) |

## Gate decisions

| Gate | Decision | By | Notes | Link |
|---|---|---|---|---|
| 1 | /go | @humpopGaming |  | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7926777495) |
| 2 | /go | @humpopGaming | Accepting all eight proposed defaults in the Gate 2 summary. | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7968143509) |

## Fix loop

No findings yet.

## Timeline

### 2026-12-19 12:54 UTC — research · started

Feature Factory started on issue #143: Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

### 2026-12-20 08:10 UTC — research · step

Brief written: BUILD, 4 pages fetched

### 2026-12-20 08:10 UTC — research · done

research complete

### 2026-12-21 21:15 UTC — research · gate

/go by @humpopGaming

### 2026-12-21 21:16 UTC — spec · qa

Q: Scope for this feature vs later? A: Both phases now (richer anonymous GA4 analytics, opt-in item-name sharing to our own API) plus the maintainer report script and guide. Later: actual categorisation fixes, a strike-through-based signal for overstated 'accepted'. (Maintainer, in chat 2026-12-19.)

### 2026-12-21 21:24 UTC — spec · qa

Q: How does the server count distinct senders of a shared item name (no user id)? A: Server derives a scrambled, daily-rotating hash of the sender's IP (HMAC with a daily salt), used only to tell senders apart; the raw IP is never stored. An item name appears in the maintainer report only once 5 distinct senders have sent it. Accepted trade-off: people on one home Wi-Fi count as one sender.

### 2026-12-21 21:27 UTC — spec · qa

Q: Retention for shared item-name records on our server? A: 90 days, enforced automatically (DynamoDB TTL). Phase 1 GA4 data keeps the Firebase project's existing retention.

### 2026-12-21 21:52 UTC — spec · qa

Q: Which events send a shared item name (opt-in only)? A: (1) a wrong suggestion the user moved to another category (from + to); (2) a not-sure Item left Uncategorised that the user later filed (to category); and (3) an Item left Uncategorised and never filed, sent when it is struck through or deleted while still Uncategorised (no 'to' category, outcome unfiled).

### 2026-12-21 21:56 UTC — spec · qa

Q: How are item names cleaned before sending? A: Cleaned for safety only, never for privacy: keep the text the user typed (case, digits, words all kept) so the maintainer sees exactly what caused the issue. Safety cleaning: strip control and invisible characters, trim, cap length at the app's Item name limit, reject non-text; the server validates the same and never interprets the text; the report escapes it on output so it cannot inject script or spreadsheet formulas. Consequence: raw names may contain personal details, so the opt-in copy, privacy policy and Play Data Safety must say so (RELEASE-CHECKLIST item).

### 2026-12-21 22:44 UTC — spec · qa

Q: Should the report show item names sent by fewer than 5 distinct senders? A: Yes - show every name, sorted by distinct-sender count; 5+ senders is a 'seen widely' marker, not a filter. (Supersedes the filtering part of Q1; the daily hashed-IP sender counting stays.)

### 2026-12-21 23:03 UTC — spec · qa

Q: Where does the report read phase 1 (outcome) data from? A: Our own server. The app sends the phase 1 categorisation events to the existing POST /events endpoint as well as GA4, via the existing offline-safe outbox, only when analytics consent is on. The report script reads only our server's data (phase 1 + phase 2); no BigQuery export and no GA4 custom-dimension setup needed for the report.

### 2026-12-21 23:04 UTC — spec · qa

Q: Offline/slow network and backward compatibility? A: All new events and shared names go through the existing outbox, sent in the background when online; no user-facing message; a server rejection drops the record (no endless retry); turning sharing off purges queued shared-name records. Server changes are additive only (new shared-names endpoint, new record type on /events); currently installed app versions keep working unchanged and simply don't send the new data; API deploys before the app.

### 2026-12-21 23:06 UTC — spec · qa

Q: What must the feature's device suite prove? A: One test each: (1) analytics on: adding an Item records a phase 1 event with source/score/versions that reaches the server; (2) Item left Uncategorised records not_sure; (3) recategorising records a correction, including after app restart (late_correction); (4) sharing off (default): no item name reaches the server; (5) sharing on: each of the three cases sends the exact typed name; (6) offline: records queue and arrive when back online; (7) turning sharing off purges queued names; (8) the report script against the local server shows outcomes and names with sender counts.

### 2026-12-21 23:15 UTC — spec · done

spec complete

### 2026-12-22 21:21 UTC — spec · gate

/go by @humpopGaming: Accepting all eight proposed defaults in the Gate 2 summary.

### 2026-12-22 22:36 UTC — code · step

33 of 34 tasks done (T034 device run is the verify stage), feature suite src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart

### 2026-12-22 22:36 UTC — code · done

code complete

### 2026-12-22 22:37 UTC — verify · blocked

the change touches infra/, which the factory never applies

### 2026-12-22 22:48 UTC — verify · unblocked

Block cleared

### 2026-12-22 23:04 UTC — verify · step

Full device suite (pre-merge): fail — 9 suites, 8.3 min

```text
integration_test/categorisation_quality_data_richer_test.dart — never passed on a dev build here
  win32 6.3.0 (6.4.0 available)
  window_to_front 0.0.4 (1.0.0 available)
  xml 7.0.1 (7.2.0 available)
  yaml 3.1.3 (3.1.4 available)
Got dependencies!
84 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
00:00 +0: loading C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart
Running Gradle task 'assembleDevDebug'...                       
Running Gradle task 'assembleDevDebug'...                          39.6s
√ Built build\app\outputs\flutter-apk\app-dev-debug.apk
Installing build\app\outputs\flutter-apk\app-dev-debug.apk...      2,527ms
00:00 +0: S1 an outcome with details reaches the server
00:04 +0: S1 an outcome with details reaches the server - did not complete [E]
00:04 +0: S2 an Item left Uncategorised records not_sure - did not complete [E]
00:04 +0: S3 a correction, and a late correction after a restart - did not complete [E]
00:04 +0: S4 sharing off: no Item name leaves the device - did not complete [E]
00:04 +0: S5 sharing on: the exact typed name for all three cases - did not complete [E]
00:04 +0: S6 offline records queue silently and arrive when back online - did not complete [E]
00:04 +0: S7 turning sharing off purges queued names - did not complete [E]
00:04 +0: S8 the report source holds outcomes and names from two senders - did not complete [E]
00:04 +0: (tearDownAll) - did not complete [E]
00:04 +0: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: (tearDownAll) (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S1 an outcome with details reaches the server (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S2 an Item left Uncategorised records not_sure (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart (did not complete)
  ... and 5 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
… 1 more lines (see the command output)
```

### 2026-12-22 23:17 UTC — verify · step

Full device suite (pre-merge): fail — 9 suites, 13.7 min

```text
integration_test/categorisation_quality_data_richer_test.dart — never passed on a dev build here
  win32 6.3.0 (6.4.0 available)
  window_to_front 0.0.4 (1.0.0 available)
  xml 7.0.1 (7.2.0 available)
  yaml 3.1.3 (3.1.4 available)
Got dependencies!
84 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
00:00 +0: loading C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart
Running Gradle task 'assembleDevDebug'...                       
Running Gradle task 'assembleDevDebug'...                          39.6s
√ Built build\app\outputs\flutter-apk\app-dev-debug.apk
Installing build\app\outputs\flutter-apk\app-dev-debug.apk...      2,527ms
00:00 +0: S1 an outcome with details reaches the server
00:04 +0: S1 an outcome with details reaches the server - did not complete [E]
00:04 +0: S2 an Item left Uncategorised records not_sure - did not complete [E]
00:04 +0: S3 a correction, and a late correction after a restart - did not complete [E]
00:04 +0: S4 sharing off: no Item name leaves the device - did not complete [E]
00:04 +0: S5 sharing on: the exact typed name for all three cases - did not complete [E]
00:04 +0: S6 offline records queue silently and arrive when back online - did not complete [E]
00:04 +0: S7 turning sharing off purges queued names - did not complete [E]
00:04 +0: S8 the report source holds outcomes and names from two senders - did not complete [E]
00:04 +0: (tearDownAll) - did not complete [E]
00:04 +0: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: (tearDownAll) (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S1 an outcome with details reaches the server (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S2 an Item left Uncategorised records not_sure (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart (did not complete)
  ... and 5 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
… 1 more lines (see the command output)
```

### 2026-12-22 23:40 UTC — verify · step

Verify: unit green (Flutter 1811, .NET 1027, coverage 92.53%); regression 8/9 pass; categorisation_quality_data_richer FAILS (S1-S3 pass, S4-S8 fail)

```text
# Verify summary: issue #143 (branch 033-categorisation-quality-data-richer, sha d81f609)

## Result: FAILED (one suite). Findings go to the fix loop.

### Unit (not device)
- Flutter `flutter test --coverage` (src/FoodManager.Flutter): PASS, 1811 passed, 0 failed. Log: scratchpad/flutter-unit.log (4m38s)
- .NET `dotnet test FoodManager.slnx`: PASS, 1027 passed, 0 failed, 0 skipped. DynamoDB Local already up on :8000. Log: scratchpad/dotnet-unit.log (40s)
- Coverage: line coverage 92.53% (13910 / 15033 lines, from coverage/lcov.info)
- Infra: FF changed reports infraChanged=true; per maintainer, Terraform already applied to dev. Not blocked on it.

### Pre-merge emulator regression (FF regression --target pre-merge, sha d81f609, emulator-5554, local API https://10.0.2.2:5001)
| Suite | Result |
|---|---|
| alexa_voice_list_option_test.dart | PASS |
| categorisation_quality_data_richer_test.dart | FAIL (see below) |
| categorization_accuracy_test.dart | PASS |
| embedder_parity_test.dart | PASS |
| household_sync_test.dart | PASS |
| multi_provider_sign_in_and_identity_test.dart | PASS |
| paywall_screenshots_test.dart | PASS |
| shopping_list_crud_test.dart | PASS |
| store_screenshots_test.dart | PASS |

Run 1 stopped after the quality suite, leaving 4 suites unrun. Run 2 completed all 9 (13.7 min total). Only the quality suite fails.

### FAILURE: integration_test/categorisation_quality_data_richer_test.dart (spec 033 S1-S8)
Two runs both failed, the same way.
- FF regression run 1 and run 2: every test "did not complete [E]" at 00:04, right after the APK installed. No assertion text captured. Logs: scratchpad/regression-1.json, scratchpad/regression-2.json.
- Direct run `flutter test --flavor dev integration_test/categorisation_quality_data_richer_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001` (scratchpad/quality-direct.log), which gives the real errors:
  - S1 an outcome with details reaches the server: PASS
  - S2 an Item left Uncategorised records not_sure: PASS
  - S3 a correction, and a late correction after a restart: PASS
  - S4 sharing off: no Item name leaves the device: FAIL. TestFailure "Server never had the expected records": `_delivered` (test line 181, called at line 281) waited for three outcome records (corrected, not_sure, late_correction, source seed) and the server export had none. Export at that point: outcomes [] and sharedNames [].
  - S5 sharing on: the exact typed name for all three cases: FAIL. StateError "Bad state: No element" in WidgetController.dragUntilVisible (scrollUntilVisible from the test helper). The finder target is not in the scrollable.
  - S6 offline records queue silently and arrive when back online: FAIL, same dragUntilVisible "No element".
  - S7 turning sharing off purges queued names: FAIL, same dragUntilVisible "No element".
  - S8 the report source holds outcomes and names from two senders: FAIL, same dragUntilVisible "No element".
- Local API check: POST /dev/categorisation/reset returns 204, GET /dev/categorisation/export?days=2 returns 200 with JSON. The endpoints work, so the S4 failure is not an unreachable API.
- Not a flaky test: both FF runs and the direct run failed the same tests. No `FF flaky` record filed.
- Not checked: whether `lastPassedOnMain` applies. These tests are new on this branch.
… 18 more lines (see the command output)
```

### 2026-12-22 23:40 UTC — verify · done

verify complete

### 2026-12-22 23:40 UTC — review · started

Fix round 1 of 3

### 2026-12-22 23:44 UTC — review · step

Round 1: 8 code-quality, 6 ux, 7 security, 1 tests

### 2026-12-22 23:44 UTC — review · done

review complete
