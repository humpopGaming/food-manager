# Pipeline — #46 Remove the redundant 'X' close button from all bottom sheets/drawers

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #61, then run `/feature-factory 46` |
| **Device-test lock** | not held |
| **Links** | [issue #46](https://github.com/humpopGaming/food-manager/issues/46) · [PR #61](https://github.com/humpopGaming/food-manager/pull/61) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| Share List sheet now has no visible dismiss control (no footer button) and relies solely on scrim tap, swipe or back, which is less discoverable and less accessible for TalkBack and switch users; this is as the issue requested, so confirm it is intended. | code-quality | false-positive | 1 |
| dart analyze --fatal-infos fails because of 19 pre-existing depend_on_referenced_packages infos: 'widgetbook' is imported but is not a pubspec dependency (*.widgetbook.dart, lib/widgetbook_main.dart). Not caused by this branch. | security | out-of-scope | 1 |
| dart analyze (pre-existing): deprecated 'onReorder' still used. | security | out-of-scope | 1 |
| dart analyze (pre-existing): deprecated 'DeviceFrameAddon' still used. | security | out-of-scope | 1 |
| dart analyze (pre-existing): function literal passed to forEach. | security | out-of-scope | 1 |
| dart analyze (pre-existing, vendored): avoid_print / forEach literals in example main. | security | out-of-scope | 1 |
| dart analyze (pre-existing, vendored): avoid_print. | security | out-of-scope | 1 |
| dart analyze (pre-existing, vendored): unintended_html_in_doc_comment. | security | out-of-scope | 1 |
| The regression tests only check that the removed keys (fm-*-close) are gone; a header X re-added under a different key would pass. | final-review | false-positive | 2 |
| Header right padding was sized for the X and the Customize Category header Row now holds a single Expanded; purely cosmetic unevenness. | final-review | false-positive | 2 |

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

### 2026-10-04 15:57 UTC — fix · started

Fix round 2 of 3

### 2026-10-04 15:57 UTC — fix · done

fix complete

### 2026-10-04 15:57 UTC — pr · blocked

the full device suite has not passed at 388580a (the last run was pass at 90abe9d)

### 2026-10-04 16:00 UTC — pr · unblocked

Block cleared

### 2026-10-04 16:00 UTC — pr · done

pr complete
