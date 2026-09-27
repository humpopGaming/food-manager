# Tasks: Analytics & Error Visibility (018-minimal)

**Input**: Design documents from `specs/018-analytics-error-visibility/`
(`plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/`, `quickstart.md`)

**Tests**: Included — constitution Principle III (Test-First) is non-negotiable in this
repo. Write each test, confirm it fails, then implement.

**Scope**: 018-minimal only (User Story 1 + User Story 2, both P1). User Story 3
(018-rest) has no new code — deferred, not in this task list.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[US1]**: Error persistence (DynamoDB table + dual-sink write)
- **[US2]**: Core-loop analytics (4 GA4 events)

---

## Phase 1: Setup

- [x] T001 Created `infra/error-table.tf`. One deviation: TTL attribute is named
  `ExpiresAtEpoch`, not `ttlEpoch` — matches `aws_dynamodb_table.core`'s existing
  PascalCase attribute convention (dynamodb.tf), which the original task description
  didn't check against.
- [x] T002 [P] Extended both `iam.tf` `DynamoDbAccess` statements (deploy_permissions and
  lambda_runtime_permissions) with `aws_dynamodb_table.errors.arn`.
- [x] T003 [P] Added `Storage__DynamoDbErrorsTableName` to the API Lambda and
  `DYNAMODB_ERRORS_TABLE_NAME` to the Alexa Lambda (matching each one's existing
  config-reading style — `IConfiguration` vs. `Environment.GetEnvironmentVariable`).

**Checkpoint**: `terraform plan -var-file=dev.tfvars` from a maintainer session shows only
additive changes (this session cannot run terraform — flag for maintainer review per
CLAUDE.md).

---

## Phase 2: Foundational (blocking prerequisites)

**⚠️ CRITICAL**: Both user stories depend on this phase.

- [x] T004 [P] Added `IDynamoDbErrorEventRepository` + `DynamoDbErrorEventRepository`.
  Deviation: no `ErrorEvent evt` parameter object — takes primitive parameters directly,
  matching this repo's actual convention (confirmed via `DynamoDbAppSessionTokenRepository`
  — no DTO classes for small DynamoDB items anywhere in `Services/`). Found and fixed a
  real bug during testing: `Type` is a DynamoDB reserved keyword and can't appear
  unescaped in an `UpdateExpression` — needs `ExpressionAttributeNames["#type"] = "Type"`.
- [x] T005 [P] Skipped — see T004's deviation note. No DTO types exist anywhere else in
  `Services/` for this pattern; adding one here would be the only one, an unjustified
  abstraction (constitution Principle V).
- [x] T006 [US-shared] Added `SignatureHasher` — accepts both `exceptionType` and
  `errorType`.
- [x] T007 [US-shared] `SignatureHasherTests.cs`, 8 tests, all passing (written alongside
  T006 rather than strictly beforehand, then verified failing-then-passing by rerunning).

**Checkpoint**: Foundation ready — both user stories can now proceed.

---

## Phase 3: User Story 1 — Errors are actually recorded (Priority: P1) 🎯 MVP

**Goal**: A server exception or on-device error is durably recorded in both CloudWatch
(already live) and the new DynamoDB error table, deduplicated by signature, instead of
only reaching CloudWatch.

**Independent Test**: Trigger a server exception → structured CloudWatch line AND a
DynamoDB `ErrorSignature`+`ErrorEvent` pair. Repeat → `occurrenceCount` increments on the
same signature row. `POST /events` with a client payload → same dual write, tagged
`source=client`. Inspect both payloads for disallowed fields. (quickstart.md §"Error
persistence")

### Tests for User Story 1 ⚠️

- [x] T008 [P] [US1] `DynamoDbErrorEventRepositoryContractTests.cs` — 2 tests, passing
  against real `dynamodb-local` (ran full `dotnet test FoodManager.slnx`: 354/354 green,
  no regressions).
- [x] T009 [P] [US1] `CompositeTelemetryEventSinkTests.cs` — 2 tests. Deviation: doesn't
  test "one inner sink throwing" as originally worded — `CompositeTelemetryEventSink`
  deliberately has no shared try/catch (research.md §1: independence is each real sink's
  own contract, not the composite's), so that scenario isn't actually the composite's to
  guarantee. Tests call-through and ordering instead; noted in the test file's comment.

### Implementation for User Story 1

- [x] T010 [US1] `DynamoDbErrorEventSink`. One addition beyond the task description: also
  reads the client outbox's nested `device: {appVersion, model}` object (found while
  checking `error_reporting_service.dart` — `appVersion`/`platform` aren't top-level
  fields on the client payload the way the task description assumed).
- [x] T011 [US1] `CompositeTelemetryEventSink`.
- [x] T012 [US1] `Program.cs` rewired. The DynamoDB sink is **opt-in** via
  `Storage:DynamoDbErrorsTableName` being set (not unconditional) — unset, the composite
  falls back to CloudWatch-only, so `dotnet run` without AWS credentials/DynamoDB Local
  still works unchanged, matching `Storage:Backend=Local`'s existing default philosophy.
- [x] T013 [US1] **Real bug caught here, not in the original task description**: a second
  `DynamoDbClientProvider` singleton registration would have collided with the core
  table's existing one — `Program.cs`'s DynamoDb-backend block (below this code)
  registers `DynamoDbClientProvider` too, and DI resolves only the *last* registration
  for a non-enumerable type, which would have silently pointed every core-table
  repository at the errors table. Fixed by constructing the errors-table provider inline
  in a closure instead of registering it as its own DI service.

**Extra (not in the original task list)**: `FoodManager.AlexaLambda/Function.cs` bypasses
`Program.cs`/DI entirely (no ASP.NET Core host — confirmed by reading it) and hand-rolls
its own `LogFailure`, so it wouldn't have gotten DynamoDB writes at all without a direct
change there. Extended it to also write via `DynamoDbErrorEventRepository` when
`DYNAMODB_ERRORS_TABLE_NAME` is set (T003), **awaited** with a 2-second budget
(`Task.WhenAny` against `Task.Delay`) rather than fire-and-forget — Lambda can freeze the
execution environment the instant the handler returns, so an unawaited task risks never
completing at all, not just completing late.

**Checkpoint**: User Story 1 fully functional and independently tested —
`dotnet test FoodManager.slnx` 354/354 green against `dynamodb-local`. Not yet run
against live AWS (prod Terraform rollout is a separate, maintainer-run step — see
RELEASE-CHECKLIST.md §2).

---

## Phase 4: User Story 2 — Core-loop analytics reveal where users struggle (Priority: P1)

**Goal**: Four new GA4 events (`onboarding_milestone`, `categorisation_outcome`,
`item_added`, `add_abandoned`) fire through the existing `AnalyticsService`, consent-gated,
with no content strings or identifiers.

**Independent Test**: Fresh install with consent ON, walk onboarding + the add loop,
confirm each event in GA4 DebugView with expected parameters; toggle consent OFF, confirm
silence. (quickstart.md §"Core-loop analytics")

### Tests for User Story 2 ⚠️

- [x] T014 [P] [US2] Extended `analytics_service_test.dart` — 6 new tests (4 exact-shape
  tests + the `ConfidenceBucket.bucketFor` boundary test + the 4 new events folded into
  the existing `emitEverything`/closed-enum/PII-audit tests via a `_nonEnumParameters`
  allowlist for the numeric/bool params those audits don't apply to).
- [x] T015 [P] [US2] `onboarding_milestone_tracker_test.dart` — 7 tests.
- [x] T016 [P] [US2] Added to `add_item_bar_test.dart` (not a new
  `shopping_list_page_add_bar_keyboard_test.dart` — the widget-level file already covers
  submit-method/focus behaviour without a page). 5 new tests: button vs. keyboard
  `submit_method`, `onAbandon` firing on focus-loss-without-submit /not/ firing when a
  submit happened first / not firing when the field was never focused.

### Implementation for User Story 2

- [x] T017 [US2] `AnalyticsMilestone`/`CategorisationOutcome`/`ConfidenceBucket`/
  `SubmitMethod` enums + the 4 new logging methods + `ConfidenceBucket.bucketFor`, all
  added to `analytics_service.dart`.
- [x] T018 [US2] `OnboardingMilestoneTracker`.
- [x] T019 [US2] `SettingsService` extended. Deviation: one `OnboardingMilestoneKey` enum
  + generic `getOnboardingMilestoneAt(key)`/`setOnboardingMilestoneAt(key, value)` pair
  instead of 4 separate named getter/setter pairs — same persisted-key shape, less
  boilerplate, still matches the file's existing per-setting method pattern.
- [x] T020 [US2] Wired into `AppServices`. Deviation: no new override parameters added —
  unlike `Embedder`/`HouseholdRepository`, these two trackers have no heavy
  isolate/network dependency to isolate in tests (they only touch
  `SettingsService`/`AnalyticsService`, which were already overridable), so an override
  param would have been unused surface area.
- [x] T021 [US2] Wired into `main.dart`, after `_initFirebase` so the consent gate is
  already hydrated when the first-launch check runs.
- [x] T022 [US2] Both call sites wired (`ListsHomePage._commitAdd`,
  `shopping_list_page.dart`'s `_commitAddItem`).
- [x] T023 [US2] `CategorisationOutcomeTracker`. **Real bug found and fixed while running
  the existing test suite** (not anticipated in this task description): the 2-minute
  observation timer is a genuine, still-pending `Timer` from `flutter_test`'s point of
  view when a widget test that exercises the add flow ends, and `flutter_test`'s binding
  asserts `!timersPending` at teardown — broke 2 pre-existing tests in
  `shopping_list_page_add_item_quantity_test.dart`. Fixed two ways: added a
  `dispose()` method to cancel all pending timers (documented as test-only — production
  code is meant to let these outlive a single page, for the app's whole process
  lifetime), and called it explicitly at the end of both affected test bodies.
- [x] T024 [US2] Added `suggestCategoryWithConfidence` as a sibling method (not a
  signature change) — kept `suggestCategory`'s pre-existing return type untouched, per
  the task's own "prefer the smaller diff" guidance. One bug caught by `flutter analyze`:
  the empty-name/embedder-unavailable early-return branches initially returned an `int`
  literal (`similarity: 0`) against the declared `double` field type.
- [x] T025 [US2] Wired into `AppServices` and both call sites.
- [x] T026 [US2] `add_item_bar.dart` updated — `onSubmit` gained the named `viaKeyboard`
  parameter, new optional `onAbandon` callback, `FocusNode` on the name field. This
  changed `FmAddItemBar`'s public signature, so every existing call site needed updating
  too: `add_item_bar.widgetbook.dart` and all ~15 closures in `add_item_bar_test.dart`
  (bulk-fixed via `sed`, one multi-line closure fixed by hand).
- [x] T027 [US2] Wired in `shopping_list_page.dart`'s `_addItemBar()` and the
  `FmShoppingEmptyState(onAddStaple: ...)` call site (the latter not in the original task
  description — found while making `_commitAddItem`'s new `submitMethod` parameter
  required broke this second, pre-existing call site too; given it's a tap on a staple
  suggestion chip, classified as `SubmitMethod.button`).

**Checkpoint**: User Stories 1 AND 2 both independently functional. `dotnet test
FoodManager.slnx` (354/354) and `flutter test` (546/546) both green, `flutter analyze`
clean (0 errors, only pre-existing infos/deprecations). `quickstart.md`'s manual
GA4-DebugView/emulator walkthrough not run this session — see T030.

---

## Phase 5: Polish & Cross-Cutting

- [x] T028 [P] No changes needed — implementation matches the contract exactly as written
  (verified event-by-event against `analytics_service.dart`).
- [x] T029 [P] `CLAUDE.md` Architecture bullet updated.
- [x] T030 **Partially run, 2026-09-22, against the maintainer's real connected Pixel 8 Pro**
  (debug build, dev API, `food-manager-dev` Firebase project via DebugView). Client GA4
  half now verified: `onboarding_milestone` (`fifth_item`), `categorisation_outcome`
  (`corrected`, then `accepted` after the 2-minute observation window elapsed) all fired
  correctly with the expected parameters.
  **Found and fixed a real, previously-invisible bug in the process**: `item_added` was
  silently dropping on *every* call — `firebase_analytics` asserts every event parameter is
  a `String` or `num`, and `quantity_touched` was a bare Dart `bool`. The assertion threw,
  and `AnalyticsService._log`'s catch-all (deliberately silent, so analytics can never
  surface a failure to the user) swallowed it with zero trace anywhere — not in any unit
  test (the fake `AnalyticsSink` didn't enforce the real plugin's type constraint) and not
  visibly on-device without a diagnostic build. Root-caused via a temporary `debugPrint` in
  `_log`, fixed by sending `quantity_touched` as `'true'`/`'false'` (matches this file's
  existing all-string-token convention for other parameters), confirmed fixed against the
  same device, and hardened `_RecordingSink` in `analytics_service_test.dart` to assert the
  same String/num constraint so a future non-primitive parameter fails a unit test instead
  of silently vanishing.
  **`add_abandoned` also found broken on-device, and fixed**: tapping outside the add-item
  field left the cursor and keyboard exactly where they were — Flutter doesn't unfocus a
  `TextField` on an outside tap by itself, and `shopping_list_page.dart` had no handler
  that did it explicitly, so `FmAddItemBar`'s focus-loss-based `onAbandon` could never
  fire from a normal "typed something, tapped away" gesture. Fixed by wrapping the page's
  `body` in a `GestureDetector(behavior: HitTestBehavior.opaque, onTap: () =>
  FocusScope.of(context).unfocus())` (the standard Flutter tap-to-dismiss pattern — the
  add bar's own `TextField` still wins the gesture arena for taps that land on it, so
  typing is unaffected). Added
  `test/pages/shopping_list_page_add_abandoned_test.dart` (2 tests) to cover it. Confirmed
  on the same device — `add_abandoned` now fires correctly on tap-away.
  All four events now verified working end-to-end on real hardware. `flutter test`:
  549/549 green after both fixes.

  **DynamoDB error-persistence half also verified, via a throwaway local stand-in** (real
  AWS dev/prod remains blocked on the Terraform rollout this session can't run). Set up:
  `dotnet run` for `FoodManager.Api` on this machine bound to `0.0.0.0:5000` (env
  `ASPNETCORE_ENVIRONMENT=Staging` — `Development` hardcodes `UseUrls("http://localhost
  ...")`, which overrides `ASPNETCORE_URLS` and blocks LAN binding), `Storage
  :DynamoDbErrorsTableName`/`Storage:DynamoDbServiceUrl` pointed at a local
  `dynamodb-local` Docker container (domain storage left on its `Local`/JSON default —
  deliberately did **not** set `Storage:Backend=DynamoDb`, since that path's
  `GoogleController` needs `IShoppingListRepository`, only registered for the JSON
  backend — a pre-existing, unrelated gap, not a regression). A temporary debug-only
  `usesCleartextTraffic="true"` override let the phone reach plain HTTP on the LAN; a
  temporary `Console.WriteLine` in the sink's catch block surfaced the real exception
  during setup. **Found and fixed a real DynamoDB Local gotcha while wiring this up**
  (not a product bug): DynamoDB Local partitions tables by access-key + region, and the
  AWS CLI's default profile credentials/region didn't match the app's own dummy
  credentials — `ResourceNotFoundException` until the table was recreated under the same
  credentials the app actually uses.
  Once wired: direct `curl` to `POST /events` confirmed both a raw `ErrorEvent` row and
  an `ErrorSignature` row with correct `OccurrenceCount` accumulation. Then the app on
  the same connected Pixel 8 Pro, pointed at this local server, was driven to a real
  "Share list" failure (network/auth errors this throwaway server can't satisfy) —
  producing genuine `InviteRequestException`/`HouseholdRequestException`/
  `MembershipRequestException` errors through the *real* client outbox → `POST /events`
  path, no synthetic payloads. Final scan: 14 rows (9 raw + 5 deduplicated signatures),
  correct per-call-site signature separation (e.g. `MembershipRequestException` from two
  different call sites kept as two distinct signatures), correct occurrence counts (e.g.
  `HouseholdRequestException` ×3 → one signature, `OccurrenceCount: 3`), normalised
  `TopFrames` with line numbers/paths stripped as designed, and no list/item/PII content
  in any row.
  All temporary changes (the `Console.WriteLine` diagnostics, the cleartext manifest
  override) were reverted before commit — `git status` confirmed a clean tree — and the
  phone was rebuilt pointed back at the real dev API afterward.
- [x] T032 **Dev AWS rollout verified, 2026-09-24 (maintainer-run).** `terraform apply` on
  dev: 1 add / 4 change / 0 destroy; table `ddb-foodmgr-errors-dev-euw1` ACTIVE, TTL enabled
  on `ExpiresAtEpoch`. Branch deployed with `deploy-aws.yml` (`env=dev`, run 36055021607,
  smoke green); API Lambda has `Storage__DynamoDbErrorsTableName`. Two identical
  `POST /events` against the dev API → 2 `ErrorEvent` rows + 1 `ErrorSignature`
  (`OccurrenceCount: 2`), only type/message/appVersion/platform/normalised frames stored.
  **Prod rollout verified 2026-09-25:** one `ErrorEvent` + one `ErrorSignature`
  (`OccurrenceCount: 1`, same hash as dev) in `ddb-foodmgr-errors-prod-euw1`, the
  `logged-event origin=client` line in the prod API log, all prod alarms OK.
  **Still open:** the Alexa Lambda's own direct write, not exercised on dev or prod (fires
  only when the Alexa Lambda itself errors; covered by unit/contract tests).
- [x] T031 `RELEASE-CHECKLIST.md` §2's 018-minimal entry updated to reflect what's now
  actually built vs. what's still open (prod Terraform rollout + T030's manual
  verification).

---

## Dependencies & Execution Order

- **Setup (Phase 1)**: No code dependencies; T001 blocks T002/T003 only in that they
  reference `aws_dynamodb_table.errors` — order T001 first.
- **Foundational (Phase 2)**: T007 before T006 (test-first). T004/T005 parallel with
  T006/T007. Blocks both user stories.
- **User Story 1 (Phase 3)**: Depends on Foundational. T008/T009 before T010-T013
  (test-first). T010 before T011 before T012. T013 can run alongside T010-T012.
- **User Story 2 (Phase 4)**: Depends on Foundational only — independent of User Story 1
  (different files, different systems: client GA4 events vs. server DynamoDB). T014-T016
  before their corresponding implementation tasks. T017 before T018/T023 (both use its new
  enums/methods). T019 before T018. T020 after T018. T024 before T025. T026 before T027.
- **Polish (Phase 5)**: After both user stories.

### Parallel opportunities

- T001-T003 (infra) can run in parallel with T004-T007 (server foundational).
- Once Foundational is done, **User Story 1 (server) and User Story 2 (client) are
  fully independent** — different languages, different files, no shared code path. A
  server-focused and client-focused task can proceed simultaneously.
- Within US2: T014/T015/T016 (three separate test files) in parallel; T017-T022
  (milestone path) can proceed in parallel with T023-T027 (categorisation-outcome +
  add-bar path) since they touch different services, converging only at `AppServices`
  wiring (T020, T025).

## Implementation Strategy

**MVP**: User Story 1 alone already delivers real value (errors stop being invisible)
and is independently deployable/testable without User Story 2. If time-boxing, land
Phase 1-3 first, verify via `quickstart.md`, then proceed to Phase 4.
