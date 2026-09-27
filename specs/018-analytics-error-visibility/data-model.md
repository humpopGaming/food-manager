# Data Model: Analytics & Error Visibility

## ErrorSignature (DynamoDB, new `ddb-foodmgr-errors-<env>-euw1` table)

| Field | Type | Notes |
|---|---|---|
| `signatureHash` (PK, as `SIG#<hash>`) | string | SHA-256 of `exceptionType` + normalised top-5 frames |
| `sk` | string | Always `META` for this item shape |
| `type` | string | Exception type name |
| `topFrames` | string | Normalised (no line numbers/offsets/file paths) top-5 frames, newline-joined |
| `firstSeenAt` | ISO 8601 string | Set once, via `if_not_exists` |
| `lastSeenAt` | ISO 8601 string | Updated on every occurrence |
| `occurrenceCount` | number | Atomic `ADD` |
| `distinctDeviceCount` | number | Deferred to 018-rest — not populated by 018-minimal (needs a device-id set structure; out of scope here per YAGNI) |
| `githubIssueNumber` | number, nullable | Never written by this spec's code (workstream E, out of scope) |
| `ttlEpoch` | number (unix seconds) | now + 90 days |

## ErrorEvent — raw (same table)

| Field | Type | Notes |
|---|---|---|
| `signatureHash` (PK, as `SIG#<hash>`) | string | Same partition as its signature |
| `sk` | string | `EVT#<occurredAt>#<id>` |
| `id` | GUID | |
| `source` | `server` \| `client` | |
| `type` | string | Exception type name |
| `message` | string | Exception message — reviewed for PII risk at payload-shape level (FR-006) |
| `stackFrames` | string[] | Raw (unnormalised) frames, for debugging a specific occurrence |
| `appVersion` | string | |
| `platform` / `deviceModel` | string | No device *identifier* — model/OS only |
| `occurredAt` | ISO 8601 string | |
| `ttlEpoch` | number (unix seconds) | now + 14 days |

No relationships beyond the shared partition key; no state transitions (both item types
are append/increment-only, expiring via TTL).

## OnboardingMilestoneTracker state (client, SharedPreferences via SettingsService pattern)

| Key | Type | Notes |
|---|---|---|
| `onboarding_milestone_first_launch_at` | ISO 8601 string, nullable | Set on first `AppServices` construction if unset |
| `onboarding_milestone_first_list_at` | ISO 8601 string, nullable | Set on first successful list creation |
| `onboarding_milestone_first_item_at` | ISO 8601 string, nullable | Set on first successful item add |
| `onboarding_milestone_fifth_item_at` | ISO 8601 string, nullable | Set when the 5th item add succeeds (needs a running total-items-added counter, see below) |
| `onboarding_total_items_added` | int | Incremented on every successful add; used only to detect the 5th-item threshold, not exposed as an event parameter |

Each `*_at` field is set at most once (first-occurrence detection); setting it also
triggers `AnalyticsService.onboardingMilestone(milestone, secondsSincePrevious)` with the
delta from whichever earlier milestone timestamp is populated (or 0 for `first_launch`,
which has no predecessor).

## Analytics events (no persisted entity — GA4 event stream)

See [contracts/analytics-events.md](./contracts/analytics-events.md) →
`specs/012-alexa-connect-experience/contracts/analytics-events.md` §"Core-loop events
(spec 018, added 2026-09-22)" for the full event/parameter schema.
