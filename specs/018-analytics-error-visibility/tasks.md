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

- [ ] T014 [P] [US2] Extend
  `src/FoodManager.Flutter/test/services/analytics_service_test.dart`: new tests for
  `onboardingMilestone(milestone, secondsSincePrevious)`,
  `categorisationOutcome(outcome, confidenceBucket, secondsSinceAdd)`,
  `itemAdded(submitMethod, quantityTouched)`, `addAbandoned()` — assert the exact event
  name/parameter map recorded on the fake `AnalyticsSink`, and that nothing is recorded
  when `enabled = false` (existing consent-gate test pattern in this file).
- [ ] T015 [P] [US2] New test file
  `src/FoodManager.Flutter/test/services/onboarding_milestone_tracker_test.dart`:
  each of the 4 milestones fires exactly once across repeated calls; `secondsSincePrevious`
  is computed from the prior milestone's persisted timestamp; state persists via the
  injected `SettingsService`/`SharedPreferences` fake (mirror `settings_service_test.dart`'s
  fake-prefs pattern).
- [ ] T016 [P] [US2] Widget test additions in
  `src/FoodManager.Flutter/test/design/lists/add_item_bar_test.dart` (or the page-level
  `shopping_list_page_add_bar_keyboard_test.dart` referenced in `add_item_bar.dart`'s own
  comments): submitting via the keyboard `onSubmitted` reports `submit_method: keyboard`;
  submitting via the submit-button `onTap` reports `submit_method: button`; a quantity
  changed from the default `1` reports `quantity_touched: true`; focusing the name field
  then losing focus with no submit reports `add_abandoned`.

### Implementation for User Story 2

- [ ] T017 [US2] In `src/FoodManager.Flutter/lib/services/analytics_service.dart`: add
  `AnalyticsMilestone` enum (`firstLaunch, firstList, firstItem, fifthItem`),
  `CategorisationOutcome` enum (`accepted, corrected`), `ConfidenceBucket` enum
  (`low, medium, high`), `SubmitMethod` enum (`keyboard, button`); add methods
  `onboardingMilestone`, `categorisationOutcome`, `itemAdded`, `addAbandoned` following the
  existing `_log('event_name', {...})` pattern (see `connectStarted` etc. for the shape).
  Add a `static ConfidenceBucket bucketFor(double similarity)` helper: `< 0.55` → low,
  `< 0.75` → medium, else high (off `kConfidenceThreshold = 0.35` floor per
  `category_matcher.dart` — values below 0.35 don't resolve to a category at all, so
  0.35 is the bucket floor, not a bucket boundary itself).
- [ ] T018 [US2] New `src/FoodManager.Flutter/lib/services/onboarding_milestone_tracker.dart`:
  `OnboardingMilestoneTracker(SettingsService settings, AnalyticsService analytics)` with
  `Future<void> recordFirstLaunch()`, `recordListCreated()`, `recordItemAdded()` (the last
  one also tracks a running `onboarding_total_items_added` counter and fires `fifthItem`
  when it hits 5). Each method is a no-op if its milestone's timestamp is already
  persisted (first-occurrence only). Persists via `SettingsService`-style
  SharedPreferences keys per `data-model.md`.
- [ ] T019 [US2] Extend `SettingsService`
  (`src/FoodManager.Flutter/lib/services/settings_service.dart`) with the 4 nullable
  timestamp getters/setters + the item-count getter/setter needed by T018, following the
  existing `getAnalyticsEnabled`/`setAnalyticsEnabled` pattern (lines ~136-152).
- [ ] T020 [US2] Wire `OnboardingMilestoneTracker` into `AppServices`
  (`src/FoodManager.Flutter/lib/services/app_services.dart`) as a constructor-built
  dependency, test-overridable like the other services.
- [ ] T021 [US2] Call `onboardingMilestoneTracker.recordFirstLaunch()` once during app
  startup (`main.dart`, after `AppServices` construction, matching where other one-time
  startup calls already live).
- [ ] T022 [US2] Call `onboardingMilestoneTracker.recordListCreated()` at the existing
  list-creation call site (`ListsHomePage` or `ShoppingListRepository` — find where a new
  list is actually persisted) and `recordItemAdded()` from `_commitAddItem` in
  `shopping_list_page.dart` (after a successful `_shoppingListRepository.add`, i.e. inside
  the `try` block after line 549, not inside the `on DuplicateItemException` branch).
- [ ] T023 [US2] New `src/FoodManager.Flutter/lib/services/categorisation_outcome_tracker.dart`:
  a small service holding an in-memory map of `itemId → (confidenceBucket, addedAt)` for
  items added this session. `suggested(itemId, similarity, addedAt)` records a pending
  entry and starts a 2-minute `Timer` that, if the entry is still pending when it fires,
  calls `analyticsService.categorisationOutcome(accepted, bucket, secondsSinceAdd)` and
  clears the entry. `corrected(itemId)` — if a pending entry exists, cancels its timer and
  immediately calls `categorisationOutcome(corrected, bucket, secondsSinceAdd)` using the
  *original* suggestion's bucket/timing, then clears the entry; a correction with no
  pending entry (item added in a prior session) is a no-op (2026-09-22 addendum: no event
  for corrections outside the observation window, to avoid firing `corrected` for an item
  whose original suggestion was never analytics-tracked).
- [ ] T024 [US2] Change `AiCategorizationService.suggestCategory`'s return shape (or add a
  sibling method) to also expose the match's `topSimilarity`/score — needed by T023's
  `suggested()` call. Check all existing callers/tests of `suggestCategory` for the
  signature change's blast radius before choosing "change return type" vs. "add a second
  method" (prefer the smaller diff).
- [ ] T025 [US2] Wire `CategorisationOutcomeTracker` into `AppServices`; call `.suggested()`
  from `_commitAddItem` right after the item is added (need the item's own id — from
  `ShoppingItem added` — and the confidence from T024); call `.corrected()` from both
  existing `correctionService.record(...)` call sites in `shopping_list_page.dart`
  (lines ~622 and ~743) using the item's id.
- [ ] T026 [US2] In `src/FoodManager.Flutter/lib/design/lists/add_item_bar.dart`: change
  `onSubmit` to also report which control triggered it (thread a `bool viaKeyboard`
  through `_submit()`, called from the two `onSubmitted` handlers with `true` and the
  submit button's `onTap` with `false`); add a `FocusNode` to the name `TextField`, and on
  focus-lost with an empty/uncommitted name field (no submit occurred since last focus),
  invoke a new `widget.onAbandon` callback.
- [ ] T027 [US2] In `shopping_list_page.dart`'s `_addItemBar()`: wire the new
  `onSubmit`/`onAbandon` shape from T026 into `analyticsService.itemAdded(submitMethod,
  quantityTouched)` (quantity_touched = `quantity != 1`) and `analyticsService.addAbandoned()`
  respectively.

**Checkpoint**: User Stories 1 AND 2 both independently functional — run both halves of
`quickstart.md`.

---

## Phase 5: Polish & Cross-Cutting

- [ ] T028 [P] Update `specs/012-alexa-connect-experience/contracts/analytics-events.md`
  if any event/parameter name changed during implementation from what's documented there
  (keep the contract authoritative — constitution-adjacent doc hygiene, not optional).
- [ ] T029 [P] Update `CLAUDE.md`'s Architecture section (the `FoodManager.Flutter`
  bullet's services list) to mention `OnboardingMilestoneTracker` and
  `CategorisationOutcomeTracker`, matching how other services are already listed there.
- [ ] T030 Run `quickstart.md` end to end on the `FoodManager_API35` emulator (client half)
  and against `dynamodb-local` (server half); record which parts were/weren't run in the
  PR description per CLAUDE.md's Definition of Done — this feature does **not** touch the
  Alexa/voice path or sync, so the emulator-suite requirement is scoped to whatever new
  widget/integration tests T016 added, not the full `integration_test/` sweep.
- [ ] T031 Update `RELEASE-CHECKLIST.md` §2's 018-minimal entry once T001-T027 are done:
  flip "not yet built on any branch" to reflect actual state, and move the prod Terraform
  rollout steps (already listed) to "ready to apply" once T001-T003 are reviewed by the
  maintainer (this session cannot run terraform).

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
