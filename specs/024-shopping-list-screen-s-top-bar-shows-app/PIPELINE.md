# Pipeline — #55 Shopping list screen's top bar shows app branding instead of the active list's name

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #58, then run `/feature-factory 55` |
| **Device-test lock** | not held |
| **Links** | [issue #55](https://github.com/humpopGaming/food-manager/issues/55) · [PR #58](https://github.com/humpopGaming/food-manager/pull/58) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| `dart analyze --fatal-infos` exits 1 with 41 info-level issues, but none are in files this diff touches. They are not security problems and the branch did not introduce them; listed here only because the gate fails. | security | false-positive | 1 |
| 19 widgetbook files under lib/design/**/*.widgetbook.dart and lib/widgetbook_main.dart import 'widgetbook', but pubspec.yaml does not list it as a dependency (not in this diff). | security | false-positive | 1 |
| lists_home_page.dart:757 uses the deprecated 'onReorder' callback; Flutter now wants 'onReorderItem' (not in this diff). | security | false-positive | 1 |
| widgetbook_main.dart:98 uses the deprecated 'DeviceFrameAddon'; widgetbook now wants 'ViewportAddon' (not in this diff). | security | false-positive | 1 |
| seed_dictionary_test.dart:140 passes a function literal to forEach (not in this diff). | security | false-positive | 1 |
| Vendored third_party/onnxruntime example and util code has about 18 lint infos: print calls in example/lib/main.dart and vad_iterator.dart, forEach literals, and angle brackets read as HTML in doc comments of list_shape_extension.dart (not in this diff). | security | false-positive | 1 |
| integration_test/alexa_voice_list_option_test.dart fails: build error — 'File google-services.json is missing. The Google Services Plugin cannot function without it.' (android/app/src/dev/google-services.json, gitignored, not supplied in this environment; lastPassedOnMain build 106) | tests | fix-now | 1 |
| integration_test/categorization_accuracy_test.dart fails: same google-services.json build error as above (lastPassedOnMain build 106) | tests | fix-now | 1 |
| integration_test/embedder_parity_test.dart fails: same google-services.json build error as above (lastPassedOnMain build 106) | tests | fix-now | 1 |
| integration_test/shopping_list_crud_test.dart fails: same google-services.json build error as above (lastPassedOnMain build 106) | tests | fix-now | 1 |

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

### 2026-10-04 09:49 UTC — fix · blocked

4 integration suites fail at build time because android/app/src/dev/google-services.json is missing in this environment (gitignored, maintainer-supplied Firebase config, unrelated to this branch diff)

### 2026-10-04 11:07 UTC — fix · unblocked

Block cleared

### 2026-10-04 11:08 UTC — fix · started

Fix round 2 of 3

### 2026-10-04 11:18 UTC — fix · step

Full device suite (pre-merge): fail — 4 suites, 6.7 min

```text
integration_test/shopping_list_crud_test.dart — build 106 (4659435)
embedder model+vocab loaded OK
══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞════════════════════════════════════════════════════
The following StateError was thrown running a test:
Bad state: No element

When the exception was thrown, this was the stack:
#0      Iterable.single (dart:core/iterable.dart:694:25)
#1      WidgetController.element (package:flutter_test/src/controller.dart:888:30)
#2      WidgetController.ensureVisible (package:flutter_test/src/controller.dart:2389:32)
#3      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart:136:18)
<asynchronous suspension>
#4      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#5      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  edit an item via double-tap, strike it through, then delete it
════════════════════════════════════════════════════════════════════════════════════════════════════
00:42 +1 -1: edit an item via double-tap, strike it through, then delete it [E]
  Test failed. See exception logs above.
  The test description was: edit an item via double-tap, strike it through, then delete it
  
00:42 +1 -1: delete a list via the edit-list sheet
00:49 +2 -1: (tearDownAll)
00:52 +2 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart: edit an item via double-tap, strike it through, then delete it

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-10-04 11:19 UTC — verify · step

3 of 4 integration suites fixed; shopping_list_crud_test shows different failure (widget visibility, not Firebase config)

```text
# Verify Round 2 Summary

**Date:** 2026-10-04

## Unit Tests

Command: `flutter test` in `src/FoodManager.Flutter`

**Result: PASSED** ✓

All tests passed (exit code 0).

## Device/Emulator Tests

### Device Status
- Device: `emulator-5554` (FoodManager_API35)
- Local API: https://10.0.2.2:5001
- Status: Available and ready

### Regression Test Results

Total runtime: 6.7 minutes

| Suite | Status | Notes |
|-------|--------|-------|
| alexa_voice_list_option_test.dart | **PASSED** ✓ | Fixed by google-services.json presence |
| categorization_accuracy_test.dart | **PASSED** ✓ | Fixed by google-services.json presence |
| embedder_parity_test.dart | **PASSED** ✓ | Fixed by google-services.json presence |
| shopping_list_crud_test.dart | **FAILED** ✗ | Different failure from round 1 |

### Failure Details

**shopping_list_crud_test.dart**

Test: "edit an item via double-tap, strike it through, then delete it"

Error:
```
The following StateError was thrown running a test:
Bad state: No element
… 38 more lines (see the command output)
```

### 2026-10-04 11:23 UTC — fix · step

Full device suite (pre-merge): fail — 4 suites, 6.7 min

```text
integration_test/shopping_list_crud_test.dart — build 106 (4659435)
embedder model+vocab loaded OK
══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞════════════════════════════════════════════════════
The following StateError was thrown running a test:
Bad state: No element

When the exception was thrown, this was the stack:
#0      Iterable.single (dart:core/iterable.dart:694:25)
#1      WidgetController.element (package:flutter_test/src/controller.dart:888:30)
#2      WidgetController.ensureVisible (package:flutter_test/src/controller.dart:2389:32)
#3      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart:136:18)
<asynchronous suspension>
#4      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#5      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  edit an item via double-tap, strike it through, then delete it
════════════════════════════════════════════════════════════════════════════════════════════════════
00:42 +1 -1: edit an item via double-tap, strike it through, then delete it [E]
  Test failed. See exception logs above.
  The test description was: edit an item via double-tap, strike it through, then delete it
  
00:42 +1 -1: delete a list via the edit-list sheet
00:49 +2 -1: (tearDownAll)
00:52 +2 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart: edit an item via double-tap, strike it through, then delete it

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-10-04 11:23 UTC — fix · step

Full device suite (pre-merge): fail — 4 suites, 6.7 min

```text
integration_test/shopping_list_crud_test.dart — build 106 (4659435)
embedder model+vocab loaded OK
══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞════════════════════════════════════════════════════
The following StateError was thrown running a test:
Bad state: No element

When the exception was thrown, this was the stack:
#0      Iterable.single (dart:core/iterable.dart:694:25)
#1      WidgetController.element (package:flutter_test/src/controller.dart:888:30)
#2      WidgetController.ensureVisible (package:flutter_test/src/controller.dart:2389:32)
#3      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart:136:18)
<asynchronous suspension>
#4      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#5      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  edit an item via double-tap, strike it through, then delete it
════════════════════════════════════════════════════════════════════════════════════════════════════
00:42 +1 -1: edit an item via double-tap, strike it through, then delete it [E]
  Test failed. See exception logs above.
  The test description was: edit an item via double-tap, strike it through, then delete it
  
00:42 +1 -1: delete a list via the edit-list sheet
00:49 +2 -1: (tearDownAll)
00:52 +2 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/024-shopping-list-screen-s-top-bar-shows-app/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart: edit an item via double-tap, strike it through, then delete it

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-10-04 11:24 UTC — fix · blocked

shopping_list_crud_test.dart edit scenario fails 2/2 under ff regression (StateError No element in ensureVisible) but passed 1/1 standalone with no local API running; pre-existing flake unrelated to this diff, reproduced in detail on issue 54

### 2026-10-04 12:29 UTC — fix · unblocked

Block cleared

### 2026-10-04 12:30 UTC — fix · started

Fix round 3 of 3

### 2026-10-04 12:35 UTC — fix · step

Full device suite (pre-merge): pass — 4 suites, 4.4 min

### 2026-10-04 12:37 UTC — fix · done

fix complete

### 2026-10-04 12:39 UTC — pr · done

pr complete
