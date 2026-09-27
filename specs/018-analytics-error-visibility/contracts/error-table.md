# Contract: DynamoDB Error Table

New dedicated table (research.md §4 naming): `ddb-foodmgr-errors-<env>-euw1`. Billing
mode on-demand, matching the existing core table.

## Key schema

Single table, two item shapes sharing a partition (spec.md §Key Entities,
2026-09-22 decision):

| Item | PK | SK | TTL attribute |
|---|---|---|---|
| ErrorSignature | `SIG#<signatureHash>` | `META` | `ttlEpoch`, 90 days |
| ErrorEvent (raw) | `SIG#<signatureHash>` | `EVT#<occurredAt>#<id>` | `ttlEpoch`, 14 days |

## Attributes

**ErrorSignature** (`SK=META`): `type` (string), `topFrames` (string, normalised),
`firstSeenAt` (ISO 8601), `lastSeenAt` (ISO 8601), `occurrenceCount` (number),
`distinctDeviceCount` (number), `githubIssueNumber` (number, nullable — never populated
by this spec's code; reserved for workstream E, out of scope), `ttlEpoch` (number, unix
seconds).

**ErrorEvent** (`SK=EVT#...`): `id` (GUID), `source` (`server` \| `client`), `type`
(string), `message` (string), `stackFrames` (string array), `appVersion` (string),
`platform`/`deviceModel` (string), `occurredAt` (ISO 8601), `ttlEpoch` (number).

## Writes

`DynamoDbErrorEventSink.TrackAsync(type, source, payload)` (implements
`ITelemetryEventSink`, called by the new `CompositeTelemetryEventSink` — research.md §1):

1. Compute `signatureHash` = SHA-256(`exceptionType` + normalised top-5 frames)
   (research.md §2).
2. `PutItem` the raw `ErrorEvent` row (unconditional).
3. `UpdateItem` the `ErrorSignature` row: `ADD occurrenceCount :one`,
   `SET lastSeenAt = :now`, `SET firstSeenAt = if_not_exists(firstSeenAt, :now)`
   (research.md §3 — atomic, no read-before-write, no rate-limiting per the
   2026-09-22 YAGNI decision).

Both writes wrapped so a failure here never propagates past `CompositeTelemetryEventSink`
(FR-004) — this sink degrades independently of `CloudWatchLogEventSink`.

## Privacy (FR-006)

No item/list/category name, note, quantity value, email, account id, or Google identity
in any attribute above. `message`/`stackFrames` are exception internals only — reviewed
per-payload-shape at implementation time, not per-occurrence, since the shape is fixed by
`ServerErrorEventLogger`/`EventsController`, not by arbitrary caller input.
