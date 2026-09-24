# Quickstart: Verifying 018-minimal

## Error persistence (User Story 1)

1. `DYNAMODB_LOCAL_URL=http://localhost:8000` with a `dynamodb-local` Docker container
   running (matches CI's fixture — see `tests/FoodManager.Api.Tests`).
2. Run `dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~DynamoDbErrorEvent"`.
3. Locally with `dotnet run --project src/FoodManager.Api`, trigger a deliberate
   exception (existing debug endpoint or a temporary throw) and confirm:
   - A `logged-event origin=server` line appears in stdout (CloudWatch sink).
   - A row appears in the local `ddb-foodmgr-errors-dev-euw1` table equivalent
     (dynamodb-local), both `ErrorSignature` (`occurrenceCount=1`) and `ErrorEvent`.
4. `POST /events` with a `client`-sourced payload; confirm the same dual write, tagged
   `source=client`.
5. Repeat step 3/4's trigger a second time; confirm `occurrenceCount` increments on the
   *same* signature row rather than creating a second one.
6. Inspect both payload shapes; confirm no item/list/category/email/account-id content
   (FR-006, SC-002).

## Core-loop analytics (User Story 2)

1. `flutter test test/services/analytics_service_test.dart test/services/onboarding_milestone_tracker_test.dart`.
2. On the `FoodManager_API35` emulator or a device, with consent ON: fresh install →
   confirm `onboarding_milestone` (`first_launch`) fires; create a list → `first_list`;
   add an item → `first_item`; add 4 more → `fifth_item`. Check GA4 DebugView for each,
   with `seconds_since_previous` present and increasing.
3. Add an item via the add bar → `item_added` with correct `submit_method` (keyboard vs.
   the add button) and `quantity_touched`.
4. Open the add bar, type nothing, dismiss it → `add_abandoned`.
5. Trigger an AI category suggestion, accept it once and correct it once → two
   `categorisation_outcome` events with `outcome` differing and a plausible
   `confidence_bucket`.
6. Toggle consent OFF in Settings → repeat steps 2–5 → confirm zero events reach
   DebugView (SC-003).
7. Confirm no bespoke session event was added — retention is read from GA4's own
   Retention report, driven by the automatic `first_open`/`session_start` events
   (2026-09-22 decision) — nothing to test here beyond "no new session event exists."

## Both stories

`dotnet test FoodManager.slnx` and `flutter test` green (SC-006) before calling
018-minimal PR-ready, per CLAUDE.md's Definition of Done. Note in the PR/summary that the
`integration_test/` emulator walkthrough above was (or wasn't) actually run — per
CLAUDE.md, a green PR check alone is not sufficient.
