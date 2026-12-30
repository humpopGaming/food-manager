# Pipeline — #149 Dropped-mid-response connections (HttpException) show a generic error instead of offline in several flows

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #174, then run `/feature-factory 149` |
| **Device-test lock** | not held |
| **Links** | [issue #149](https://github.com/humpopGaming/food-manager/issues/149) · [PR #174](https://github.com/humpopGaming/food-manager/pull/174) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| The new isConnectivityFailure helper calls itself the one definition, but AppUpdateService._reportUnexpected (Socket/Timeout only) and HttpMyRecipesRepository._reportUnlessOffline (Socket/Timeout/Http, no Handshake) still keep their own narrower lists; no user-visible effect found where onError is ErrorReportingService.report, which filters these anyway. | code-quality | fix-now | 1 |
| No test shows that an HttpException during AlexaConnectionService.refresh() now takes the quiet background-retry path, a behaviour change named in the #149 triage (only confirmLink, sign-out and friendlyAlexaError are covered). | code-quality | fix-now | 1 |
| When removeMember now succeeds on a 404 because the household is gone, the Lists Home collaborators sheet removes only the tapped person and keeps showing the other cached members, although the service has just dropped that household's member cache. | code-quality | fix-now | 1 |
| dart analyze --fatal-infos fails on a changed file: 'onReorder' is deprecated and should be replaced with onReorderItem (the line predates this branch, commit d6381a4a). | security | out-of-scope | 1 |
| The cso audit could not run because its launcher is not installed; the diff was reviewed by hand against the security-review criteria instead. | security | false-positive | 1 |
| The household-gone fix (1c9757a) covers only the two collaborators sheets: the Share List sheet, opened from both My Lists (lists_home_page.dart:418) and the list page (shopping_list_page.dart:548), drops only the tapped row after a successful 404 removal, so it still shows the other members of a household that no longer exists. | code-quality | fix-now | 2 |
| isConnectivityFailure is documented as 'the one definition', but the invite-link join handler (root_shell_page.dart:141) and recipe search (recipes_browse_tab.dart:154) still check only SocketException/TimeoutException, with no user-visible effect found where the report goes to ErrorReportingService, which filters all four types. | code-quality | fix-now | 2 |

## Timeline

### 2026-12-30 15:45 UTC — code · started

Bug-fix run started on issue #149: Dropped-mid-response connections (HttpException) show a generic error instead of offline in several flows

### 2026-12-30 15:45 UTC — code · step

Batched bug #152 onto this branch

### 2026-12-30 15:45 UTC — code · step

Batched bug #154 onto this branch

### 2026-12-30 15:46 UTC — code · step

Batched bug #165 onto this branch

### 2026-12-30 15:46 UTC — code · step

Batched bug #167 onto this branch

### 2026-12-30 16:11 UTC — code · step

5 tasks done, feature suite none (bug batch: unit and widget regression tests in test/)

### 2026-12-30 16:12 UTC — code · done

code complete

### 2026-12-30 16:40 UTC — verify · step

Full device suite (pre-merge): pass — 10 suites, 15.8 min

### 2026-12-30 16:41 UTC — verify · step

Unit flutter test passed (93.47% line coverage); device regression pass 2 passed 10/10 suites, but a 16:35 app swap by another session means the device results are unconfirmed; device lock released

```text
# Verify summary: issue #149 (batch with #152, #154, #165, #167)
Branch 038-dropped-mid-response-connections, sha 16843cf.

## Unit tests
- flutter test (src/FoodManager.Flutter): PASS, all tests passed (+1925).
- Coverage (flutter test --coverage, lcov): 93.47% line coverage (14723 / 15752 lines).
- changed: backendChanged=false, infraChanged=false (no infra-apply block). Only unit command was flutter test.

## Device run (FoodManager_API35, emulator-5554, dev flavor, local API https://10.0.2.2:5001)
Regression pass 1: incomplete after 6 suites (all passed), 4 remaining. No failures.
Regression pass 2: result=pass, 10 of 10 suites passed, 15.8 min.

| Suite | Pass 2 |
|---|---|
| alexa_voice_list_option_test.dart | pass |
| categorisation_quality_data_richer_test.dart | pass |
| categorisation_telemetry_accepted_test.dart | pass |
| categorization_accuracy_test.dart | pass |
| embedder_parity_test.dart | pass |
| household_sync_test.dart | pass |
| multi_provider_sign_in_and_identity_test.dart | pass |
| paywall_screenshots_test.dart | pass |
| shopping_list_crud_test.dart | pass |
| store_screenshots_test.dart | pass |

## Interference warning (coordinator notice)
Another session installed a different branch's dev app on emulator-5554 at about 16:35 on 30 Dec 2026, during these runs.
- No suite failed or lost the app, so no flaky-test issue was filed.
- The suites in pass 2 ran after 16:35 could have run the other branch's build. I could not confirm which build each suite ran against. The Food Manager package is not installed on the emulator now (pm list packages shows nothing), so the installed build cannot be checked afterwards.
- These pass results are therefore NOT confirmed as this branch's build. A clean re-run on a quiet emulator is needed before treating them as verified.

## Evidence / agent-checks
Not run by me: evidence (ff evidence) and agent-checked scenarios (agent-checks.md) were not run in this session.

## Cleanup
local-api stopped; device lock released.

```

### 2026-12-30 17:03 UTC — verify · step

Full device suite (pre-merge): fail — 10 suites, 9.9 min

```text
integration_test/categorisation_quality_data_richer_test.dart — never passed on a dev build here
#1      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/038-dropped-mid-response-connections/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart:270:35)
<asynchronous suspension>
#2      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#3      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  S3 a correction, and a late correction after a restart
════════════════════════════════════════════════════════════════════════════════════════════════════
01:34 +2 -1: S3 a correction, and a late correction after a restart [E]
  Test failed. See exception logs above.
  The test description was: S3 a correction, and a late correction after a restart
  
01:34 +2 -1: S4 sharing off: no Item name leaves the device
embedder model+vocab loaded OK
02:10 +3 -1: S5 sharing on: the exact typed name for all three cases
embedder model+vocab loaded OK
02:53 +4 -1: S6 offline records queue silently and arrive when back online
embedder model+vocab loaded OK
03:30 +5 -1: S7 turning sharing off purges queued names
embedder model+vocab loaded OK
04:22 +6 -1: S8 the report source holds outcomes and names from two senders
embedder model+vocab loaded OK
04:49 +7 -1: (tearDownAll)
04:56 +7 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/038-dropped-mid-response-connections/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-12-30 17:27 UTC — verify · step

Full device suite (pre-merge): pass — 10 suites, 15.1 min

### 2026-12-30 17:27 UTC — verify · step

unit 1925 passed; device 10/10 passed; one flaky (#173)

```text
flutter test 1925 passed, line coverage 93.47%.
Full device suite from scratch at 16843cf: 10/10 passed, 15.1 min, local API.
Earlier runs discarded: another session installed an app on the emulator during the first; one failure (S3, categorisation_quality_data_richer) passed 8/8 alone and is filed as flaky #173.
Evidence: not available for a bug run.

```

### 2026-12-30 17:27 UTC — verify · done

verify complete

### 2026-12-30 17:27 UTC — review · started

Fix round 1 of 3

### 2026-12-30 17:30 UTC — review · step

Round 1: 3 code-quality, 2 security, 0 tests

### 2026-12-30 17:30 UTC — review · done

review complete

### 2026-12-30 17:43 UTC — fix · started

Fix round 2 of 3

### 2026-12-30 18:01 UTC — fix · step

Full device suite (pre-merge): pass — 10 suites, 14.3 min

### 2026-12-30 18:08 UTC — fix · started

Fix round 3 of 3

### 2026-12-30 18:26 UTC — fix · step

Full device suite (pre-merge): pass — 10 suites, 14.0 min

### 2026-12-30 18:26 UTC — fix · done

fix complete

### 2026-12-30 18:27 UTC — pr · done

pr complete
