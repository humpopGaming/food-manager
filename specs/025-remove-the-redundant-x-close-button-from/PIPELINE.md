# Pipeline — #46 Remove the redundant 'X' close button from all bottom sheets/drawers

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | fix — round 1 of 3 |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 46` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #46](https://github.com/humpopGaming/food-manager/issues/46) |

## Gate decisions

None yet.

## Fix loop

No findings yet.

## Timeline

### 2026-10-04 15:40 UTC — code · started

Bug-fix run started on issue #46: Remove the redundant 'X' close button from all bottom sheets/drawers

### 2026-10-04 15:43 UTC — code · step

1 fix done (4 sheet headers), regression tests updated in test/design/lists

### 2026-10-04 15:43 UTC — code · done

code complete

### 2026-10-04 15:52 UTC — verify · step

Full device suite (pre-merge): pass — 4 suites, 6.1 min

### 2026-10-04 15:52 UTC — verify · step

unit 642 pass, 4/4 device suites pass

```text
Unit: flutter test (src/FoodManager.Flutter) - 642 passed, 0 failed.
Coverage: not configured.
Device regression (pre-merge, emulator-5554, local API): pass, 6.1 min.
- alexa_voice_list_option_test: pass
- categorization_accuracy_test: pass
- embedder_parity_test: pass
- shopping_list_crud_test: pass
Failures: none. Evidence: not available (bug run has no feature suite). No agent-checks.md.

```

### 2026-10-04 15:52 UTC — verify · done

verify complete

### 2026-10-04 15:53 UTC — review · started

Fix round 1 of 3

### 2026-10-04 15:55 UTC — review · step

Round 1: 1 code-quality, 7 security, 0 tests

### 2026-10-04 15:55 UTC — review · done

review complete
