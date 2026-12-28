# Fix: Regression on main: dev build 1660 fails the device suites

Issue #156. `main` fails the full device suite on dev, so every feature is held
at Gate 3 until this is merged and a later dev build passes. The failing suites are the red
tests: make them pass without weakening them. A flaky test is fixed, not skipped.

## What the dev run reported

Dev build **1660** (commit `5929eb1`, [Deploy to Dev run](https://github.com/humpopGaming/food-manager/actions/runs/51302976133)) fails the device suites. Found by the Feature Factory run for #143.

Every feature is held at Gate 3 until a fix is merged and a later dev build passes.

### `integration_test/categorisation_quality_data_richer_test.dart`

```text
  Expected: <204>
    Actual: <404>
  
  package:matcher                                                                                                                                                    expect
  package:flutter_test/src/widget_tester.dart 473:18                                                                                                                 expect
  c:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart 73:3  _reset
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                                                                             _GuaranteeSink.add
  c:/Users/atSim/AppData/Local/Temp/flutter_tools.3503e92e/flutter_test_listener.33d3d1a9/listener.dart 56:22                                                        main.<fn>
  
00:03 +0 -7: S8 the report source holds outcomes and names from two senders
00:04 +0 -8: S8 the report source holds outcomes and names from two senders [E]
  Expected: <204>
    Actual: <404>
  
  package:matcher                                                                                                                                                    expect
  package:flutter_test/src/widget_tester.dart 473:18                                                                                                                 expect
  c:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart 73:3  _reset
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                                                                             _GuaranteeSink.add
  c:/Users/atSim/AppData/Local/Temp/flutter_tools.3503e92e/flutter_test_listener.33d3d1a9/listener.dart 56:22                                                        main.<fn>
  
00:04 +0 -8: (tearDownAll)
00:05 +0 -8: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S1 an outcome with details reaches the server
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S2 an Item left Uncategorised records not_sure
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S4 sharing off: no Item name leaves the device
  ... and 4 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
```

### `integration_test/multi_provider_sign_in_and_identity_test.dart`

```text

When the exception was thrown, this was the stack:
#4      _Http.resetEmailCodes (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart:98:5)
<asynchronous suspension>
#5      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart:415:5)
<asynchronous suspension>
#6      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#7      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

This was caught by the test expectation on the following line:
  file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart line 98
The test description was:
  7. Alexa's voice list is on another phone: a blocking dialog on any page (issue #93)
════════════════════════════════════════════════════════════════════════════════════════════════════
00:13 +1 -6: 7. Alexa's voice list is on another phone: a blocking dialog on any page (issue #93) [E]
  Test failed. See exception logs above.
  The test description was: 7. Alexa's voice list is on another phone: a blocking dialog on any page (issue #93)
  
00:13 +1 -6: (tearDownAll)
00:14 +1 -6: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 1. email-code sign-in end to end
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 2. linked sign-in methods: list, add, remove, refuse last
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 3. merge after proof of both
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 5. Alexa connect with a non-Google sign-in, by account
  ... and 2 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
```
