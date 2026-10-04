# Pipeline — #55 Shopping list screen's top bar shows app branding instead of the active list's name

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | fix — round 1 of 3 |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 55` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #55](https://github.com/humpopGaming/food-manager/issues/55) |

## Gate decisions

None yet.

## Fix loop

No findings yet.

## Timeline

### 2026-10-04 09:27 UTC — code · started

Bug-fix run started on issue #55: Shopping list screen's top bar shows app branding instead of the active list's name

### 2026-10-04 09:38 UTC — code · step

1 task done, regression test test/pages/shopping_list_page_title_test.dart

### 2026-10-04 09:38 UTC — code · done

code complete

### 2026-10-04 09:43 UTC — verify · step

Full device suite (pre-merge): fail — 4 suites, 1.6 min

```text
integration_test/alexa_voice_list_option_test.dart — build 106 (4659435)
  ===== asynchronous gap ===========================
  package:flutter_tools/src/android/gradle.dart 236:5                AndroidGradleBuilder.buildApk
  ===== asynchronous gap ===========================
  package:flutter_tools/src/android/android_device.dart 570:7        AndroidDevice.startApp
  ===== asynchronous gap ===========================
  package:flutter_tools/src/test/integration_test_device.dart 57:39  IntegrationTestTestDevice.start
  ===== asynchronous gap ===========================
  package:flutter_tools/src/test/flutter_platform.dart 680:51        FlutterPlatform._startTest.<fn>
  ===== asynchronous gap ===========================
  package:flutter_tools/src/base/async_guard.dart 108:24             asyncGuard.<fn>
  
00:00 +0 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/alexa_voice_list_option_test.dart: loading C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/alexa_voice_list_option_test.dart

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors

FAILURE: Build failed with an exception.

* What went wrong:
Execution failed for task ':app:processDevDebugGoogleServices'.
> File google-services.json is missing. 
  The Google Services Plugin cannot function without it. 
  Searched locations: C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\src\dev\debug\google-services.json, C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\src\debug\dev\google-services.json, C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\src\dev\google-services.json, C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\src\debug\google-services.json, C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\src\devDebug\google-services.json, C:\repos\food-manager.worktrees\024-shopping-list-screen-s-top-bar-shows-app\src\FoodManager.Flutter\android\app\google-services.json

* Try:
> Run with --stacktrace option to get the stack trace.
> Run with --info or --debug option to get more log output.
> Run with --scan to generate a Build Scan (Powered by Develocity).
> Get more help at https://help.gradle.org.

… 127 more lines (see the command output)
```

### 2026-10-04 09:44 UTC — verify · step

Unit tests passed; integration tests blocked by missing google-services.json

```text
# Verify Stage Summary - Issue #55

## Unit Tests
**Status: PASSED**
- Command: `flutter test` in `src/FoodManager.Flutter`
- Result: All 643 tests passed
- Time: ~57 seconds

## Device Tests (Integration Tests)
**Status: BLOCKED** - Missing google-services.json (Firebase config, gitignored)

All four integration test suites failed with the same root cause:
- Missing file: `android/app/src/dev/google-services.json`
- Error: `File google-services.json is missing. The Google Services Plugin cannot function without it.`

All suites show `lastPassedOnMain: build 106 (4659435)`, confirming this is a pre-existing infrastructure issue, not a regression from the current change.

### Failed Suites:
1. `integration_test/alexa_voice_list_option_test.dart` - FAILED (build 27s)
2. `integration_test/categorization_accuracy_test.dart` - FAILED (build 19s)
3. `integration_test/embedder_parity_test.dart` - FAILED (build 17s)
4. `integration_test/shopping_list_crud_test.dart` - FAILED (build 17s)

Total device test time: 1.6 minutes

## Evidence
Not collected (device tests could not build due to missing Firebase config)

## Agent-Checked Scenarios
None required (this is a simple AppBar title string change with widget test coverage)

## Summary
Unit tests pass completely (643 tests). Integration test failures are due to missing google-services.json Firebase configuration file, which is gitignored and not a regression from this change. The file must be provided by the maintainer before device tests can run.

```

### 2026-10-04 09:44 UTC — verify · done

verify complete

### 2026-10-04 09:44 UTC — review · started

Fix round 1 of 3

### 2026-10-04 09:46 UTC — review · step

Round 1: 0 code-quality, 6 security, 4 tests

### 2026-10-04 09:46 UTC — review · done

review complete
