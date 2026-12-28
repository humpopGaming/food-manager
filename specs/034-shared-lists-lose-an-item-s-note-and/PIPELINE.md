# Pipeline — #127 Shared lists lose an Item's note and Strike-through after syncing

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #150, then run `/feature-factory 127` |
| **Device-test lock** | not held |
| **Links** | [issue #127](https://github.com/humpopGaming/food-manager/issues/127) · [PR #150](https://github.com/humpopGaming/food-manager/pull/150) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| The error-reporting rule still names only SocketException/TimeoutException as unreported connectivity failures, although report() now also drops HandshakeException and HttpException (docs/premium-delivery-plan.md line 34 repeats the old pair). | code-quality | fix-now | 1 |
| Other connectivity classifiers still exclude HttpException, so a connection dropped mid-response during member removal or leave, account deletion or the Alexa connect check is treated as a generic failure rather than offline (shared_list_actions.dart:48, account_deletion_service.dart:94, alexa_connection_service.dart:18/100/335, auth_service.dart:450, recipe_widgets.dart:13). | code-quality | out-of-scope | 1 |
| The new Note field (and the existing Name/Unit strings) has no server-side length cap on POST /households/{id}/items, invite create/redeem seeding (ShoppingItemDto.ToItem via HouseholdsController and UserAccountsController SeedAsync) or the existing PUT path, so a household member can store arbitrarily large notes that then go to every member on each 30 s poll and can push a DynamoDB item past its 400 KB limit and cause 500s. RecipesController already caps Notes at 5000 characters; add a matching check here. | security | out-of-scope | 1 |
| The new test name 'enqueueAdd() sends the note, Strike-through and collected state (#127)' uses 'collected', which CONTEXT.md lists as a term to avoid (as a synonym for Strike-through and for Delete). Use 'purchased' (isPurchased) instead. | final-review | fix-now | 3 |

## Timeline

### 2026-12-21 23:58 UTC — code · started

Bug-fix run started on issue #127: Shared lists lose an Item's note and Strike-through after syncing

### 2026-12-21 23:58 UTC — code · step

Batched bug #130 onto this branch

### 2026-12-21 23:58 UTC — code · step

Batched bug #144 onto this branch

### 2026-12-22 00:09 UTC — code · step

3 bugs fixed, feature suite none

### 2026-12-22 00:09 UTC — code · done

code complete

### 2026-12-22 01:48 UTC — verify · step

Full device suite (pre-merge): pass — 8 suites, 27.5 min

### 2026-12-22 01:49 UTC — verify · step

All unit tests pass (flutter 1736, dotnet 902), coverage 92.51%, full pre-merge emulator suite passes 8/8 including household_sync_test; store_screenshots hang needed a re-run

```text
# Verify: issue #127 (bug batch: #127, #130, #144) — branch 034-shared-lists-lose-an-item-s-note-and

Sha tested: 1d83b97a23a8db49b5e74e1632f6c0ccb9ae70de. Base: ab9893a61f8ebdfb834706af4e4870248f1e0507.
changed: 24 files, backendChanged=true, infraChanged=false (no infra-apply block).
affectedAreas: lib/services/household_sync_service.dart, lib/services/household_repository.dart

## Unit results
- flutter test (src/FoodManager.Flutter): PASS — "All tests passed!" (1736 tests).
- dotnet test FoodManager.slnx: PASS — 902 passed, 0 failed, 0 skipped (FoodManager.Api.Tests). DynamoDB Local was started on :8000 (container foodmanager-dynamodb-local) before the run.

## Coverage
- flutter test --coverage: line coverage 92.51% (LH 13517 / LF 14612, from coverage/lcov.info).

## Full suite (pre-merge, emulator emulator-5554, local API https://10.0.2.2:5001)
| Suite | Result | Time |
|---|---|---|
| integration_test/alexa_voice_list_option_test.dart | PASS | 320 s |
| integration_test/categorization_accuracy_test.dart | PASS | 156 s |
| integration_test/embedder_parity_test.dart | PASS | 112 s |
| integration_test/household_sync_test.dart | PASS | 260 s |
| integration_test/multi_provider_sign_in_and_identity_test.dart | PASS | 255 s |
| integration_test/paywall_screenshots_test.dart | PASS | 207 s |
| integration_test/shopping_list_crud_test.dart | PASS | 197 s |
| integration_test/store_screenshots_test.dart | PASS | 140 s |

Overall: result "pass", failed: [] (regression run 4, 27.5 min).

**integration_test/household_sync_test.dart (note + Strike-through step): PASSED** on this sha.

## Failures
None. No suite failed; no flaky-test records were needed (no re-runs for failures).

## Run incident (not a suite failure)
- Regression pass 3 hung on integration_test/store_screenshots_test.dart: the test VM came up at 00:48 and produced no further output for ~55 min. I killed that ff process tree (my process only) and re-ran `FF regression --target pre-merge`; pass 4 completed all 8 suites (pass). Earlier suites in passes 1–2 and paywall/CRUD in pass 3 were already recorded as passed and were not re-run in pass 4 — the pass 4 result lists all 8 as passed.
- Worth a look: store_screenshots_test.dart can hang indefinitely on this emulator; the ff regression call has no effective per-call stop in this run.

## Evidence
- `FF evidence`: not available ("a bug run has no feature suite to capture").

## Agent-checked scenarios
… 6 more lines (see the command output)
```

### 2026-12-22 01:50 UTC — verify · done

verify complete

### 2026-12-22 01:50 UTC — review · started

Fix round 1 of 3

### 2026-12-22 01:53 UTC — review · step

Round 1: 2 code-quality, 1 security, 0 tests

### 2026-12-22 01:53 UTC — review · done

review complete

### 2026-12-22 01:55 UTC — fix · started

Fix round 2 of 3

### 2026-12-22 01:55 UTC — fix · step

Round 2: docs-only fix 1aed4c3; regression at 1d83b97 still valid (docs-only since); code-quality re-check of the doc fix: 0 findings

### 2026-12-22 01:58 UTC — fix · started

Fix round 3 of 3

### 2026-12-22 02:16 UTC — fix · step

Full device suite (pre-merge): pass — 8 suites, 11.7 min

### 2026-12-22 02:17 UTC — fix · step

Re-verify at 08899ac: unit tests pass (flutter + dotnet 902), device regression pass on all 8 suites, no flakes

```text
# Re-verify #127 (bug batch #127, #130, #144)

- SHA tested: 08899ac36ee4400e04000877b2e58d595a13b0b3 (branch 034-shared-lists-lose-an-item-s-note-and)
- infraChanged: false (no stop)

## Unit results
- `flutter test` (src/FoodManager.Flutter): PASS, "All tests passed!"
- `dotnet test FoodManager.slnx`: PASS, 902 passed / 0 failed (FoodManager.Api.Tests)

## Device regression (pre-merge, emulator-5554, local API https://10.0.2.2:5001)
Run 1: result incomplete (6 suites passed, 2 not yet run), 9.2 min.
Run 2: result PASS, 11.7 min. No hangs, no failures, no flakes.

| Suite | Result |
|---|---|
| integration_test/alexa_voice_list_option_test.dart | PASS |
| integration_test/categorization_accuracy_test.dart | PASS |
| integration_test/embedder_parity_test.dart | PASS |
| integration_test/household_sync_test.dart | PASS |
| integration_test/multi_provider_sign_in_and_identity_test.dart | PASS |
| integration_test/paywall_screenshots_test.dart | PASS |
| integration_test/shopping_list_crud_test.dart | PASS (run 2) |
| integration_test/store_screenshots_test.dart | PASS (run 2) |

Per-suite times were not reported by ff; total run time was 9.2 min (run 1) + 11.7 min (run 2).

## Failures
None.

## Flaky records filed
None.

## Cleanup
- local-api stopped: yes
- device lock released: yes

```

### 2026-12-22 02:17 UTC — fix · done

fix complete

### 2026-12-22 02:18 UTC — pr · done

pr complete
