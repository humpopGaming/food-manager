# Research and decisions — 033 Categorisation quality data

Inputs: `market-research.md`, issue #143, the maintainer's grilling answers (spec.md Clarifications), and the current code. Every decision below is either set by those answers or is an implementation choice that does not change behaviour the maintainer decided. Unsettled product choices stay in spec.md "Open questions".

## D-1 Constitution: opt-in Item names leaving the device

- **Decision**: Phase 2 is allowed under Principle IV as an explicit, recorded exception: user data (Item names) leaves the device for a non-sync reason **only** when the user turns on "Help improve categorisation" (off by default), with no identifier, a 90-day server retention, and a queue purge when turned off. Categorisation stays on-device. Phase 1 is ordinary anonymous analytics already permitted by Principle IV's second paragraph.
- **Rationale**: Principle IV requires "explicit justification" for routing more user data through the server; opt-in + no identifier + withdrawal + retention is that justification.
- **Constitution**: Principle IV currently says items "never leave the device except via the explicit actions above" (sharing, designation). Phase 2 therefore needs a Principle IV amendment (MINOR, v2.4.0, like v2.1.0) adding opt-in name sharing as a further explicit action; tasks.md T019 lands it before any phase 2 code, for the maintainer's approval at PR review.
- **Alternatives**: hashing names on device (rejected: the maintainer needs readable words to fix the seed dictionary); lower-casing/normalising for privacy (rejected by the maintainer: safety cleaning only).

## D-2 Where phase 1 data for the report lives

- **Decision**: Send each outcome to GA4 (dashboards) **and** as outbox record type `categorisation-outcome` to `POST /events`; the server stores it in the categorisation-quality store; the report reads only our server.
- **Rationale**: maintainer answer; avoids BigQuery export and GA4 custom-dimension setup.

## D-3 `/events` routing must not touch the error pipeline

- **Finding**: today every `/events` record goes to `ITelemetryEventSink` → `CloudWatchLogEventSink` (an `LogError` "logged-event origin=client" line, counted by the client-report alarm and read by `scan-errors.ps1`/`file-issues.ps1`) and, when configured, the DynamoDB error table.
- **Decision**: `EventsController` checks the type first; `categorisation-outcome` is validated against its contract and written to `ICategorisationQualityRepository` only. All other types keep today's path unchanged.
- **Consequence**: the API must be deployed before the app (an old API would log outcomes as client errors). Recorded in RELEASE-CHECKLIST.md.

## D-4 Shared-names endpoint

- **Decision**: new `POST /categorisation/shared-names` (unauthenticated, like `/events`), own API Gateway route with the same throttle as `/events` (rate 10, burst 20). Not a new `/events` type, because it needs the sender hash and its own cap, and it keeps user text out of the error path entirely.

## D-5 Sender hash with a daily salt

- **Decision**: `senderHash = HMAC-SHA256(dailySalt, clientAddress)` truncated to 16 hex chars, where `clientAddress` is resolved by the existing `RequestClientIp` (IPv6 by its /64). `dailySalt` is 32 random bytes created on first use for each UTC day, stored with a TTL of 2 days (conditional put; a race loser re-reads), never logged. After the TTL the salt is gone, so past hashes cannot be recomputed from an address.
- **Alternatives**: a salt derived from a server secret + date (rejected: anyone with the secret could recompute hashes for any address and day, and IPv4 is small enough to brute-force).
- **Consequence**: distinct senders can only be counted per day; the report shows "sender-days" (spec Open question 6). No client address resolves → hash `unknown`, still stored, still capped as one sender.

## D-6 Per-sender daily cap

- **Decision**: atomic counter per (day, senderHash) with a 2-day TTL; over the cap → `429` and the client drops the record. Default 200, configurable `CategorisationQuality:SharedNamesPerSenderPerDay` (spec Open question 3).

## D-7 Retention

- **Decision**: shared names keep the UTC day only (the same details go to GA4 at about the same moment): `ExpiresAtEpoch = start of that day + 90 days` (native DynamoDB TTL; the JSON store prunes on write). Phase 1 outcomes: configurable `CategorisationQuality:OutcomeRetentionDays`, default 90 pending spec Open question 1.

## D-8 Model and seed versions without manual bumps

- **Finding**: `seed_embeddings.json` has `version: 1` (hand-set) and `model` (a provenance string).
- **Decision**: `tools/categorization/embed_seeds.py` additionally writes `modelSha` (first 12 hex of SHA-256 of `model.onnx`) and `seedSha` (first 12 hex of SHA-256 of the canonical JSON of labels + items). The app reads them from the seed asset (already loaded) — no hashing at runtime. A unit test hashes the shipped `model.onnx` and seed content and fails if they differ, so a regenerated model without regenerated seeds fails `flutter test` (satisfies FR-009 and the README's "regenerate in the same commit" rule). Regenerating the seed asset is the one-time step in this feature.

## D-9 Outbox sharing and size

- **Decision**: keep the single `OutboxRepository` and add per-type limits: telemetry types (`categorisation-outcome`, `categorisation-shared-name`) are capped at 50 records together, oldest evicted first, so they never push out `client-error` or household-sync records. Add `removeWhereType(type)` for the sharing-off purge.
- **Flush**: a new `CategorisationTelemetrySender` with the same triggers as `ErrorReportingService` (resume, periodic timer, after enqueue), flushing only its two types, single in-flight run, stop at first retryable failure. Result per record: delivered (2xx) → ack; rejected (400/404/409/413/422/429) → ack (drop, no retry); anything else / network / timeout → keep. Same max record age as error reports.
- Phase 1 records are only enqueued while analytics is on; turning analytics off also removes queued `categorisation-outcome` records (no consent → not sent later).

## D-10 Stored suggestion on the Item

- **Decision**: new optional `suggestion` object on `ShoppingItem` (device-local JSON): `categoryKey`, `similarity`, `margin`, `source`, `exactSeedMatch`, `modelSha`, `seedSha`, `addPath`, `addedAt`, `state` (`pending` → `resolved` → `moved`; `notSure` → `filed`/`unfiled`). The in-memory 2-minute timer is replaced by a persisted deadline: on add, `state=pending`; a move before `addedAt + 2 min` → `corrected`; a timer (and a sweep on app start/resume) resolves expired `pending` as `accepted`. `late_correction` fires on the first move with `state=resolved` or `notSure`. After a move `state=moved`/`filed`, so later moves record nothing.
- **Household sync**: server Items do not carry `suggestion`; `HouseholdSyncService` merge copies a local Item's `suggestion` onto the incoming copy of the same id. Voice Items filed on sync get a suggestion with `addPath=voice_sync`.

## D-11 Match details

- **Decision**: `CategoryMatch` gains `winningSource` (the source of the highest-similarity neighbour voting for the winner; `none` when Uncategorised with an empty pool), `margin` (winner score minus runner-up score, normalised by winner score; 1 when only one Category voted, as there is no runner-up, and 0 for a tie or no candidates) and `nearestCategoryId` (best Category even when below threshold, for `not_sure`). `exactSeedMatch` is computed in `AiCategorizationService`: case-insensitive trimmed equality of the Item name with a seed item text. Pure functions, unit-tested; Categorisation results are unchanged (the accuracy gate must still pass).

## D-12 Report script

- **Decision**: `categorisation-report.ps1 -Env local|dev|prod -Days 30 -OutFile <path>`; fetch layer: `dev`/`prod` use `aws dynamodb query` on the table's day-partitioned keys (read-only), `local` uses the Development-only `GET /dev/categorisation/export` on the local API. Aggregation and escaping live in `CategorisationReport.psm1` (pure, Pester-tested like `ErrorScan.psm1`). Output: JSON file + console tables + optional `-CsvOut` where every name is prefixed with `'` if it starts with `= + - @` tab or CR, and quotes are doubled; console/JSON output strips nothing but never evaluates text. PowerShell 5.1 compatible (no `?.`, `??`, `&&`).

## Category keys

Default Category ids are fixed in `assets/data/categories.json` (`00000000-000N-...`). Map by id: `produce, dairy, bakery, meat_and_fish, tinned_and_jarred, frozen, drinks, snacks, household, uncategorised`; anything else → `custom`. Never derived from the current name, so a renamed default keeps its key and no user text leaks.
