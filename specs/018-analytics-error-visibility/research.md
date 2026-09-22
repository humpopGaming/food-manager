# Research: Analytics & Error Visibility

All open questions from the spec's Clarifications sessions (2026-09-10, 2026-09-22) are
resolved there. This file covers implementation-level research needed to act on those
decisions against the actual current codebase.

## 1. Fan-out to two sinks (CloudWatch + DynamoDB)

**Decision**: A `CompositeTelemetryEventSink : ITelemetryEventSink` wrapping an ordered
list of inner sinks (`CloudWatchLogEventSink`, new `DynamoDbErrorEventSink`), registered
in `Program.cs` in place of the current direct `CloudWatchLogEventSink` registration.
Each inner sink already swallows its own exceptions (see `CloudWatchLogEventSink.TrackAsync`);
the composite calls each in turn without a shared try/catch, so one sink's failure can't
suppress the other's write (FR-004 — "sinks MUST degrade independently").

**Rationale**: `ITelemetryEventSink` is already the single seam both `EventsController`
and `ServerErrorEventLogger` depend on (constructor injection, one interface). A
composite preserves that — no consumer code changes — versus switching both consumers to
take `IEnumerable<ITelemetryEventSink>` and iterate themselves, which duplicates the
"don't let one failure block another" logic in two places instead of one.

**Alternatives considered**: Inject `IEnumerable<ITelemetryEventSink>` directly into
`EventsController`/`ServerErrorEventLogger` — rejected, spreads fan-out concern into two
consumers instead of one dedicated class, and Test-First (constitution III) is easier
against one composite's contract than two call sites doing the same iteration.

## 2. Signature hash computation

**Decision**: In the new `DynamoDbErrorEventSink.TrackAsync`, before writing: extract
`exceptionType` and `stackTrace` from the JSON payload already assembled by
`ServerErrorEventLogger`/`EventsController` (same shape both sources already produce —
`message`, `exceptionType`, `stackTrace`), normalise the top 5 frames (strip line
numbers, memory offsets, file paths — keep only method/class names) and SHA-256 the
concatenation of `exceptionType + normalisedFrames`. This matches the spec's "hash of
exception type + normalised top ~5 stack frames" (FR-002) and keeps hashing entirely
server-side (2026-09-22 decision) since both server and client payloads already carry the
same three fields into the sink by the time it runs.

**Rationale**: Confirmed via reading `ServerErrorEventLogger.LogAsync` and
`EventsController.Post` — both already produce a `JsonElement` payload with
`exceptionType`/`stackTrace`(-shaped) fields before calling `TrackAsync`, so the sink can
hash without needing new fields threaded through from the client.

**Open item for implementation** (not blocking, resolve during `/speckit.tasks` or in a
unit test): confirm the client's `POST /events` payload for a client-side error uses the
*same* field names (`exceptionType`/`stackTrace`) as the server's. If the client's
`ErrorReportingService` uses different keys, the hash function needs to normalise across
both shapes or the client payload needs a field-name alignment — check
`lib/services/error_reporting_service.dart` during implementation.

## 3. DynamoDB atomic increment for signature rows

**Decision**: `UpdateItem` with `ADD occurrenceCount :one`, `SET lastSeenAt = :now`, and a
conditional `SET firstSeenAt = if_not_exists(firstSeenAt, :now)` — a single idempotent
write per occurrence, no read-before-write. Matches the "no rate-limiting for
018-minimal" decision: this is already the cheapest possible correct write, no batching
needed at current volume.

**Rationale**: Standard DynamoDB counter pattern; no new dependency, `AWSSDK.DynamoDBv2`
is already used for the spec-013 core table.

## 4. Terraform resource naming

**Decision**: Follow `NAMING.md`'s existing convention (`<resource-type>-foodmgr-<name>-<env>-euw1`
for compute, `ddb-foodmgr-<name>-<env>-euw1` for tables per the existing
`ddb-foodmgr-core-<env>-euw1`). New table: `ddb-foodmgr-errors-<env>-euw1`.

**Rationale**: Consistency with the existing single-table's naming; confirmed pattern by
reading `NAMING.md` and `infra/dynamodb.tf` (spec 013).

## 5. GA4 event contract location

**Decision**: Extend `specs/012-alexa-connect-experience/contracts/analytics-events.md`
in place (the existing closed-contract file `analytics_service.dart` references in its
top comment) rather than starting a new contract file under spec 018's own directory,
since `AnalyticsService` is one class with one contract regardless of which spec added
which event. Spec 018's own `contracts/` folder holds a short pointer file only.

**Rationale**: Avoids two competing "source of truth" files for the same enum-like
event/parameter contract; matches how the code already treats it as one evolving
document.
