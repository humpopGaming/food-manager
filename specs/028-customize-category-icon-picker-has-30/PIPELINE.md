# Pipeline — #44 Customize Category icon picker has 30 icons — cap display at 12 without deleting the rest

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | fix — round 1 of 3 |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 44` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #44](https://github.com/humpopGaming/food-manager/issues/44) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| Saved non-picker icon: no tile shows selected when the sheet opens. | code-quality | out-of-scope | 1 |
| Test variable chocolateIcon now points at the meat icon; stale name. | code-quality | fix-now | 1 |
| Nothing marks the 18 catalog icons beyond the picker's 12 as intentionally dormant; add a clear comment. | code-quality | fix-now | 1 |
| No test covers a saved non-picker icon rendering where categories are displayed (category management row). | code-quality | fix-now | 1 |
| integration_test/shopping_list_crud_test.dart 'delete a list via the edit-list sheet' fails at line ~169: _waitForGone times out waiting for the edit sheet's EditableTextState to disappear; same file flaked differently in another run today (timeouts at start). Passed on main build 111. Harden the test's timing (like #57 did for the double-tap). | tests | fix-now | 1 |

## Timeline

### 2026-10-04 20:47 UTC — code · started

Bug-fix run started on issue #44: Customize Category icon picker has 30 icons — cap display at 12 without deleting the rest

### 2026-10-04 20:51 UTC — code · step

Picker capped to first 12 of _iconCatalog (full catalog kept); group chips derived from the 12; saved non-picker icons preserved; tests added, 661 pass, analyze clean

### 2026-10-04 20:51 UTC — code · done

code complete

### 2026-10-04 20:52 UTC — verify · started

Fix round 1 of 3

### 2026-10-04 21:03 UTC — verify · step

Full device suite (pre-merge): fail — 4 suites, 8.1 min

```text
integration_test/shopping_list_crud_test.dart — build 111 (31cfb23)
0.2314, colorSpace: ColorSpace.sRGB) TextDecoration.none, textAlign: start, keyboardType:
TextInputType(name: TextInputType.text, signed: null, decimal: null), autofillHints: [],
spellCheckConfiguration: SpellCheckConfiguration(disabled, service: null, text style: null, toolbar
builder: null), dependencies: [Directionality, MediaQuery, _EffectiveTickerMode], state:
EditableTextState#ecaa7(tickers: tracking 1 ticker)),
] to disappear

When the exception was thrown, this was the stack:
#0      _waitForGone (file:///C:/repos/food-manager.worktrees/028-customize-category-icon-picker-has-30/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart:67:7)
<asynchronous suspension>
#1      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/028-customize-category-icon-picker-has-30/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart:169:5)
<asynchronous suspension>
#2      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#3      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  delete a list via the edit-list sheet
════════════════════════════════════════════════════════════════════════════════════════════════════
01:26 +2 -1: delete a list via the edit-list sheet [E]
  Test failed. See exception logs above.
  The test description was: delete a list via the edit-list sheet
  
01:26 +2 -1: (tearDownAll)
01:30 +2 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/028-customize-category-icon-picker-has-30/src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart: delete a list via the edit-list sheet

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-10-04 21:04 UTC — verify · step

Integration tests failed: shopping_list_crud_test.dart regression

```text
## Verification Summary - Issue #44

### Unit Tests
**Status: PASSED**
- flutter test (src/FoodManager.Flutter): 661 tests passed
- Exit code: 0

### Integration Tests (Regression Suite)
**Status: FAILED**

Full suite results:
| Suite | Status | Notes |
|-------|--------|-------|
| integration_test/alexa_voice_list_option_test.dart | PASSED | |
| integration_test/categorization_accuracy_test.dart | PASSED | |
| integration_test/embedder_parity_test.dart | PASSED | |
| integration_test/shopping_list_crud_test.dart | FAILED | delete a list via the edit-list sheet |

**Failed Test Details:**
- Test: "delete a list via the edit-list sheet"
- Suite: integration_test/shopping_list_crud_test.dart
- Issue: Test is waiting for a text input field (EditableTextState) to disappear but times out
- Last passed on main: build 111 (commit 31cfb23)
- Classification: Regression from this branch

Failure excerpt:
```
Timeout waiting for [EditableTextState#ecaa7(...)] to disappear

The test was unable to find the expected state change within the timeout period.
Test failed at line 169 in shopping_list_crud_test.dart calling _waitForGone()
```

**Total test run time:** 8.1 minutes
**Target:** pre-merge

### Coverage
Not configured for this project.

### Device Tests
… 13 more lines (see the command output)
```

### 2026-10-04 21:04 UTC — verify · done

verify complete

### 2026-10-04 21:05 UTC — review · step

Round 1: 4 code-quality, 0 security, 1 tests

### 2026-10-04 21:05 UTC — review · done

review complete
