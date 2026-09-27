# Implementation Plan: Analytics & Error Visibility

**Branch**: `worktree-018-analytics-error-visibility` | **Date**: 2026-09-22 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `specs/018-analytics-error-visibility/spec.md`

## Summary

Two independent pieces, both already partly built:

1. **Error persistence (User Story 1, 018-minimal)** — the CloudWatch half already works
   (`CloudWatchLogEventSink`, live on `main`). What's missing is a new dedicated DynamoDB
   table for raw error rows + deduplicated signature rows, keyed `PK=SIG#<signatureHash>`
   with `SK=META` (signature) / `SK=EVT#<occurredAt>#<id>` (raw), hashed server-side in
   `ServerErrorEventLogger`. Plus the already-written `infra/monitoring.tf` log
   groups/filters/alarms need a prod Terraform rollout (ops task, tracked in
   `RELEASE-CHECKLIST.md` §2, not part of this plan's code).
2. **Core-loop analytics (User Story 2, 018-minimal)** — four new GA4 events
   (`categorisation_outcome`, `item_added`, `add_abandoned`, plus onboarding-milestone
   events) added to the existing `AnalyticsService`/`AnalyticsSink` pattern, gated by the
   existing consent toggle. A new `OnboardingMilestoneTracker` service detects
   first-occurrence milestones and computes inter-milestone timing.

018-rest (deeper telemetry/analysis, User Story 3) is out of scope for this plan — it has
no new code, only downstream GA4/BigQuery analysis once 018-minimal ships real data.

## Technical Context

**Language/Version**: Dart 3.3+ (Flutter client), C# / .NET 10 (`FoodManager.Api`)

**Primary Dependencies**: `firebase_analytics` (existing), `AWSSDK.DynamoDBv2` (existing,
new table only — no new NuGet package), `shared_preferences` (existing, via
`SettingsService` pattern)

**Storage**: New dedicated DynamoDB table for error events (not the spec-013 single core
table — see spec.md's 2026-09-22 clarifications for rationale); `SettingsService`
(SharedPreferences-backed) for `OnboardingMilestoneTracker` state

**Testing**: `flutter_test` (client: `AnalyticsService`, `OnboardingMilestoneTracker`,
widget tests for `add_abandoned` trigger points) + xUnit (server: `ServerErrorEventLogger`
signature hashing/normalisation, DynamoDB contract tests against `dynamodb-local`,
matching the existing `*ContractTests.cs` pattern)

**Target Platform**: Android app (client half) + AWS Lambda behind API Gateway (server
half) — no new platform surface

**Project Type**: mobile-app + coordinating server (existing structure, no new project)

**Performance Goals**: N/A — telemetry writes are fire-and-forget, must never block a
request or app interaction (FR-004, constitution-consistent with the existing outbox
pattern)

**Constraints**: No error payload may contain user data or a personal identifier
(FR-006); a telemetry write failure must degrade silently (FR-004); analytics must be
inert when consent is off, with no event even constructed (FR-008, matches existing
`AnalyticsService._log` gate)

**Scale/Scope**: Pre-invite tester pool (single digits to low tens of testers) — informs
the 2026-09-22 decision to skip signature-row rate-limiting as premature (YAGNI)

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First**: Pass. All new client code is Dart in
  `src/FoodManager.Flutter`; the new DynamoDB table is server-side coordination
  (error aggregation), not a second client.
- **II. Repository/Service Separation**: Pass. New client logic lives in
  `lib/services` (`OnboardingMilestoneTracker`, extended `AnalyticsService`), called
  from existing repositories (`ShoppingListRepository`, `CategoryRepository`) and the
  add-bar widget — never from a page directly constructing analytics calls. No new
  state-management/DI package.
- **III. Test-First**: Applies as normal — tests before implementation for both the new
  DynamoDB code path and the new analytics events.
- **IV. Local-First by Default, Opt-In Server Sync**: Pass, per the principle's explicit
  analytics carve-out (v2.1.0) — no user data (item/list/category content, email,
  account id) in any error or analytics payload (FR-006), consent-gated and
  non-blocking (FR-008). The new DynamoDB error table stores anonymous
  operational/diagnostic data, not *user data* as the principle defines it — same
  status as the existing CloudWatch sink it supplements.
- **V. Simplicity and YAGNI**: Pass. A new dedicated table is justified by a genuinely
  different access pattern from the core table (see spec.md rationale), not
  speculative. Signature-row rate-limiting explicitly deferred (2026-09-22 decision)
  until real volume justifies it, rather than built pre-emptively.

No violations to record in Complexity Tracking.

## Project Structure

### Documentation (this feature)

```text
specs/018-analytics-error-visibility/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md         # Phase 1 output
├── quickstart.md         # Phase 1 output
├── contracts/
│   └── analytics-events.md   # GA4 event/parameter contract (extends spec 012's file)
└── tasks.md              # Phase 2 output (/speckit.tasks — not created here)
```

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/services/
│   ├── analytics_service.dart          # extend: 4 new events + confidence-bucket helper
│   └── onboarding_milestone_tracker.dart   # new
├── lib/pages/ (add-bar widget only)        # wire item_added / add_abandoned triggers
└── test/services/
    ├── analytics_service_test.dart         # extend
    └── onboarding_milestone_tracker_test.dart  # new

src/FoodManager.Api/
├── Services/
│   ├── ServerErrorEventLogger.cs       # extend: signature hash + write to new table
│   └── DynamoDbErrorEventRepository.cs # new
└── ...

src/FoodManager.Shared/  (only if a shared interface is warranted — see research.md)

tests/FoodManager.Api.Tests/
└── DynamoDbErrorEventRepositoryContractTests.cs  # new, dynamodb-local backed

infra/
└── error-table.tf        # new DynamoDB table resource (Terraform)
```

**Structure Decision**: No new top-level project. Extends the existing
`FoodManager.Flutter` client and `FoodManager.Api` server in place, following the
established `lib/services` / `Services/` conventions. The new DynamoDB table is a new
Terraform resource in `infra/`, not a new table in the spec-013 single-table module.

## Complexity Tracking

*No Constitution Check violations — table not needed.*
