# Feature Specification: Analytics & Error Visibility

**Feature Branch**: `018-analytics-error-visibility`

**Created**: 2026-09-10

**Status**: Draft

**Input**: User description (grilling 2026-09-10, workstream D): "(12) We need product
analytics to know where users are struggling — today only the ~8-event Alexa connect
funnel exists. Expand it, on GA4, behind the existing consent toggle, structured so the
backend can be swapped later. (9, logging half) Server + client error events currently
target Application Insights (Azure) and, post-AWS-migration, are being silently dropped by
`NoOpTelemetryEventSink`. Route them to CloudWatch structured logs AND a DynamoDB error
table (raw events + deduplicated signature rows). This unblocks workstream E."

Full decision rationale: [../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md)
§"018".

## Clarifications

### Session 2026-09-10

- Q: Analytics backend? → A: Stay on GA4, build the taxonomy behind the existing
  `AnalyticsSink` interface so it's swappable. No PostHog now (YAGNI).
- Q: Consent model for the expansion? → A: One toggle for everything (connect funnel +
  new events + Crashlytics from 014). No granular opt-outs. No item/list/category
  content, no personal identifier, ever. Disclosure copy updated once.
- Q: Top signals to instrument? → A: In order — categorisation quality, onboarding
  drop-off, add-item friction, retention proxy. Defer rage signals + feature discovery.
- Q: Where do errors land on AWS? → A: CloudWatch structured logs (primary) + DynamoDB
  error table (raw + deduped signature rows with TTL).
- Q: Minimal slice before the tester invite? → A: The error-sink fix + the four priority
  events. Everything else is post-invite.

### Session 2026-09-22 (grilling, pre-plan)

Code-state check before this session: the CloudWatch sink (`CloudWatchLogEventSink`,
unconditional in `Program.cs`, no `NoOpTelemetryEventSink` remaining) and
`infra/monitoring.tf`'s log groups/metric filters/alarms are already on `main` — that part
of User Story 1 is pre-existing spec-004/013 work, not new. Still genuinely unbuilt: the
DynamoDB error table + signature rows, and all four priority GA4 events (only `alexa_*`
connect-funnel events exist in `analytics_service.dart` today). See
`RELEASE-CHECKLIST.md` §2 for the corrected status line.

- Q: Existing single core table (`ddb-foodmgr-core-prod-euw1`, spec 013) or a new
  dedicated table for error data? → A: New dedicated table — different access pattern
  (write-heavy, TTL-churned, queried by signature not household) and keeps a bad
  error-volume spike from contending with the shopping-list table's capacity.
- Q: Key schema? → A: One table, PK=`SIG#<signatureHash>`. Signature rows: SK=`META`.
  Raw rows: SK=`EVT#<occurredAt>#<id>`, same partition — no secondary index needed to list
  a signature's raw events or to atomically increment its counter.
- Q: TTL values, given the deployed privacy policy already says "Error reports are kept
  for about 30 days"? → A: Raw rows 14 days (inside the disclosed cap), signature rows 90
  days (they carry no personal data per FR-010, so aren't "error reports" under that
  disclosure).
- Q: The edge case requiring signature-row update rate-limiting/batching — build it now?
  → A: No. Pre-invite error volume is tiny; a plain atomic `UpdateItem` ADD is cheap and
  safe at that scale. Dropped from 018-minimal's acceptance criteria (was edge case 4);
  revisit only if real volume proves it necessary, and prefer punting to the workstream E
  watcher agent (out of scope here) over building a limiter speculatively (YAGNI).
- Q: Where is the signature hash computed? → A: Server-side only, in
  `ServerErrorEventLogger` — one implementation instead of duplicating normalisation logic
  in Dart and C#. Client payload shape is unchanged.
- Q: FR-009's "session event... enables day-1/3/7 return" — build a bespoke event? → A:
  No. Firebase's automatic `first_open`/`session_start`/`user_engagement` (per anonymous
  app-instance-id) already drive GA4's built-in retention/cohort reports for free. Confirm
  during 018-rest that those reports actually answer SC-005; only add a custom event if
  they can't. FR-009 is revised accordingly (see below).
- Q: `categorisation_outcome`'s `confidence_bucket` — what are the boundaries? → A:
  Three buckets off the existing 0.35 resolve floor (`category_matcher.dart`,
  `kConfidenceThreshold`): low 0.35–0.55, medium 0.55–0.75, high 0.75–1.0.
- Q: Where does onboarding-milestone state (first launch/list/item/5th item timestamps,
  first-occurrence detection, inter-milestone timing) live? → A: A new
  `OnboardingMilestoneTracker` service (SharedPreferences-backed via `SettingsService`'s
  pattern), called by `ShoppingListRepository`/`CategoryRepository` after a successful
  add/create. Keeps `AnalyticsService` a thin stateless logging wrapper and milestone
  detection out of pages, per the repository/service separation principle.
- Q: What exactly triggers `add_abandoned`? → A: The add-item input closes (back, tap-away,
  sheet dismiss, navigating away) while it had focus and no item was successfully added in
  that open/close cycle — not narrowed to explicit dismiss actions only.

## User Scenarios & Testing *(mandatory)*

### User Story 1 — Errors are actually recorded (Priority: P1) — *018-minimal*

A server exception or an on-device error is durably recorded and queryable, instead of
being silently dropped.

**Independent Test**: Trigger a server exception in a request handler → a structured JSON
line appears in CloudWatch Logs and a row appears in the DynamoDB error table. Trigger an
on-device error with the app online → same, arriving via the existing client outbox →
`POST /events`. Inspect both payloads: no item/list/category content, no email/account id.

**Acceptance Scenarios**:

1. **Given** the server hits an unhandled exception, **When** it is captured, **Then** a
   structured log line is written to CloudWatch AND an error row is written to the
   DynamoDB error table, and the request still returns an appropriate error response.
2. **Given** an on-device error is queued in the client outbox, **When** it flushes to
   `POST /events`, **Then** it is persisted to both sinks the same way, tagged
   `source=client`.
3. **Given** repeated occurrences of the same error, **When** they are recorded, **Then**
   a single **signature row** (hash of exception type + normalised top ~5 frames)
   accumulates an occurrence count and first/last-seen timestamps, alongside the raw
   rows.
4. **Given** any error payload, **When** inspected, **Then** it contains no item names,
   category names, list names, notes, quantity values, email, account id, or Google
   identity.
5. **Given** error rows, **When** they age past their TTL, **Then** DynamoDB removes them;
   signature rows persist longer than raw rows.
6. **Given** the Lambda has no `ApplicationInsights:ConnectionString`, **When** it starts,
   **Then** the new sink is active (not `NoOp`) and the startup warning about dropped
   events is gone or updated.

---

### User Story 2 — Core-loop analytics reveal where users struggle (Priority: P1) — *018-minimal for the 4 priorities*

Product analytics cover the moments that matter, on GA4, behind the consent toggle.

**Independent Test**: With consent ON, walk a fresh install through onboarding and the add
loop; confirm the expected events arrive in the GA4 DebugView with the expected
parameters and **no** content strings. Toggle consent OFF; confirm nothing is sent.

**Acceptance Scenarios**:

1. **Given** consent is ON, **When** a user completes onboarding milestones (first
   launch → first list → first item → 5th item), **Then** an event fires at each with
   timing since the previous milestone.
2. **Given** consent is ON, **When** the AI suggests a category and the user accepts or
   corrects it, **Then** a `categorisation_outcome` event fires with `{outcome:
   accepted|corrected, confidence_bucket, seconds_since_add}` and **no** item or category
   string.
3. **Given** consent is ON, **When** a user opens the add bar and dismisses it without
   adding, **Then** an `add_abandoned` event fires; when they add, an `item_added` event
   fires with `{submit_method: keyboard|button, quantity_touched: bool}` and no name.
4. **Given** consent is ON, **When** the app is opened, **Then** a session event enables
   day-1/3/7 return and sessions-per-week analysis without any user identifier.
5. **Given** consent is OFF, **When** any of the above occur, **Then** no event is
   transmitted and none is queued.
6. **Given** the `AnalyticsSink` interface, **When** events are emitted, **Then** all go
   through it (no direct `FirebaseAnalytics` calls outside the GA4 sink implementation).

---

### User Story 3 — Deeper telemetry and analysis (Priority: P2) — *018-rest, post-invite*

**Acceptance Scenarios**:

1. **Given** real tester data, **When** the maintainer builds funnels/retention views in
   GA4 (or BigQuery export), **Then** the taxonomy supports onboarding-funnel,
   categorisation-accuracy, add-friction, and retention questions without schema changes.
2. **Given** categorisation-outcome events over time, **When** analysed, **Then** the
   real-world suggestion-acceptance rate is measurable per confidence bucket.
3. **Given** the sink abstraction, **When** GA4 proves insufficient, **Then** swapping to
   another backend is a change confined to a new `AnalyticsSink` implementation + config.

---

### Edge Cases

- Error captured while offline (client) → queued in the outbox (existing behaviour),
  flushed later; if consent for diagnostics is OFF at flush time, crash diagnostics (014
  P1-5) are dropped but functional error events for server-side aggregation still flow
  (these carry no personal data and are not "analytics" — see FR-010).
- GA4 unavailable (no `google-services.json`, debug build) → analytics inert, app
  unaffected (existing guard).
- Error-table write fails → the CloudWatch log line still succeeds; never block the
  request or crash on a telemetry write.
- Extremely high error volume → not rate-limited in 018-minimal (2026-09-22 decision,
  YAGNI at pre-invite scale); a plain atomic increment is the write path. Revisit if real
  volume warrants it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The server MUST persist every captured error event (server exceptions and
  client-forwarded events via `POST /events`) to CloudWatch as a structured JSON line AND
  to a DynamoDB error table.
- **FR-002**: The DynamoDB error table MUST hold raw event rows and deduplicated
  **signature rows** (hash of exception type + normalised top ~5 stack frames) with
  occurrence count, first-seen, last-seen, and a nullable `githubIssueNumber`.
- **FR-003**: Raw error rows MUST have a 14-day TTL; signature rows MUST have a 90-day
  TTL (2026-09-22 decision — raw rows stay inside the privacy policy's disclosed ~30-day
  "error reports" retention; signature rows carry no personal data per FR-010 so aren't
  covered by that disclosure).
- **FR-004**: A telemetry write failure MUST NOT fail the originating request or crash the
  server; sinks MUST degrade independently.
- **FR-005**: The new sink(s) MUST be selected the same way as the existing
  `ITelemetryEventSink` (config-driven), and the "events dropped" startup warning MUST
  reflect reality.
- **FR-006**: No error payload MUST contain user data or a personal identifier (item /
  category / list names, notes, quantity values, email, account id, Google identity,
  invite codes).
- **FR-007**: Product analytics MUST be emitted only through the `AnalyticsSink`
  interface; the GA4 implementation is the only place `firebase_analytics` is called.
- **FR-008**: A single consent toggle MUST gate all product analytics and crash
  diagnostics; when OFF, nothing is transmitted or queued for either.
- **FR-009**: The analytics taxonomy MUST cover, at minimum: onboarding milestones with
  inter-milestone timing; `categorisation_outcome` (accepted/corrected, confidence
  bucket — low 0.35–0.55 / medium 0.55–0.75 / high 0.75–1.0 off the existing
  `kConfidenceThreshold` floor, seconds-since-add); add-loop events (`item_added` with
  submit method + quantity-touched flag, `add_abandoned` on an add-bar close with no
  successful add in that cycle) — all without content strings or identifiers. Day-1/3/7
  retention is answered by Firebase's automatic `first_open`/`session_start` events
  (2026-09-22 decision); no bespoke session event is built unless GA4's built-in
  retention reports prove insufficient during 018-rest.
- **FR-010**: Anonymous server-side error aggregation (signature rows, counts) is **not**
  gated by the client analytics toggle — it carries no personal data, is server-owned,
  and is required for operability (consistent with spec 004 and constitution v2.1.0).
- **FR-011**: The disclosure copy MUST be updated once to name "usage patterns and crash
  diagnostics" and MUST remain non-blocking.
- **FR-012**: The client error-outbox path (`registerGlobalHandlers` /
  `startAutomaticFlushing`) is already wired and MUST be left intact — only the server
  sink behind `POST /events` changes.

### Key Entities

- New dedicated DynamoDB table (not the spec-013 single core table — different access
  pattern; 2026-09-22 decision). Single table, two item shapes sharing a partition:
- **ErrorSignature** — PK=`SIG#<signatureHash>`, SK=`META`: `{type, topFrames,
  firstSeenAt, lastSeenAt, occurrenceCount, distinctDeviceCount, githubIssueNumber?,
  ttlEpoch (90 days)}`.
- **ErrorEvent (raw)** — PK=`SIG#<signatureHash>`, SK=`EVT#<occurredAt>#<id>`: `{id,
  source (server|client), type, message, stackFrames[], appVersion,
  platform/deviceModel, occurredAt, ttlEpoch (14 days)}`. `signatureHash` computed
  server-side only, in `ServerErrorEventLogger`.
- **Analytics events** — GA4 event names + parameter schema (no entity; documented in
  `data-model.md` at plan time).

## Success Criteria *(mandatory)*

- **SC-001** *(018-minimal)*: A deliberately triggered server exception and a client error
  both appear in CloudWatch and the DynamoDB error table within a minute; repeats
  increment one signature row.
- **SC-002** *(018-minimal)*: No error payload contains any disallowed field (audited).
- **SC-003** *(018-minimal)*: The four priority analytics events fire with correct
  parameters in GA4 DebugView on a consent-ON walkthrough and are silent on consent-OFF.
- **SC-004**: The `NoOpTelemetryEventSink` "events are being dropped" startup path is no
  longer reachable in the deployed configuration.
- **SC-005** *(018-rest)*: After ≥ 2 weeks of tester data, the maintainer can answer "what
  fraction of AI category suggestions do users correct, by confidence bucket?" and "where
  in onboarding do users drop off?" from GA4 without new instrumentation.
- **SC-006**: `dotnet test FoodManager.slnx` (incl. DynamoDB contract tests for the error
  table) and `flutter test` green.

## Out of Scope

- Alerting / notifications on error volume (that is workstream E — the watcher agent).
- A maintainer-facing error dashboard UI.
- Session replay, heatmaps, or any third-party analytics SDK.
- `setUserId` / any cross-session user identification.
- Migrating the existing Alexa connect funnel (kept as-is).
- Retiring Application Insights resources in Azure (part of the spec 013 decommission).

## Dependencies & Assumptions

- `AnalyticsService` / `AnalyticsSink` (`lib/services/analytics_service.dart`) and the
  consent gate exist (spec 012).
- `ErrorReportingService` + `OutboxRepository` + `EventsClient` (client) and
  `EventsController` + `ITelemetryEventSink` + `ServerErrorEventLogger` (server) exist
  (spec 004).
- Terraform for the new DynamoDB table / attributes + CloudWatch log config is
  maintainer-run (agent blocked from aws/terraform) — this spec produces the code +
  Terraform changes; the owner applies them.
- Crashlytics itself is spec 014 P1-5; this spec only shares its consent gate.

## Backlog / Follow-on (added 2026-09-22)

- **018-minimal's own prod Terraform rollout is still pending, and is bigger than it
  looks.** Confirmed by running `terraform plan -var-file=prod.tfvars` against the real
  prod state (2026-09-22, while fixing an unrelated smoke-Lambda IAM permission — see
  RELEASE-CHECKLIST.md §2's 018-minimal prod-rollout steps, already tracked there): the
  plan is 12 to add, 4 to change, 0 to destroy, and it's *all* still outstanding —
  the 3 CloudWatch log groups, the `ServerErrorEvents`/`ClientErrorEvents` metric
  filters, the 3 CloudWatch alarms, the `POST /events` API Gateway route, and the SNS
  email subscription (to `humpop.gaming@gmail.com`) are **all** missing from prod, not
  just partially applied. **Before applying**: the 3 log groups (`alexa`, `api`,
  `smoke`) must be `terraform import`-ed first — they already exist (the Lambdas are
  live and logging), so applying without importing will fail with
  `ResourceAlreadyExistsException` partway through (per `infra/README.md`'s own
  warning and the RELEASE-CHECKLIST step that already says this). Not done as part of
  this session — only the two IAM policy statements were applied narrowly via
  `-target`, so this whole rollout is still open and un-imported.

- **Detect a user disabling the Food Manager skill in the Alexa app.** Found during Firebase
  Analytics verification testing: `alexaLinked`/"Connected" status is read purely from our own
  `IAlexaOAuthTokenRepository.HasActiveTokenAsync` (checked by every client
  `refresh()`/`hydrate()`/`maybeRefresh()`), and nothing subscribes to Alexa's proactive
  `SKILL_DISABLED` skill event, so the server is never told when this happens. Reproduced
  directly: disabling the skill left the app showing "Connected" indefinitely, and a voice
  command against a disabled skill never reaches `FoodManager.AlexaLambda` at all (Alexa
  rejects it before dispatch), so nothing is logged either — a silent failure with no user-facing
  message anywhere. Candidate fix: subscribe to `SKILL_DISABLED` (and maybe
  `SKILL_PERMISSION_CHANGED`) in the skill manifest, handle the event in
  `FoodManager.AlexaLambda` to mark the link stale server-side, and surface that staleness in the
  app. Needs a skill manifest change, a skill redeploy, and verification against the real Alexa
  app on a connected device (same weight as this spec's other work) — not built as part of
  018-minimal.

## Execution Notes

Next: `/speckit.plan`. Fourth workstream. **Split delivery**: 018-minimal (error sink +
4 events) lands before the tester invite; 018-rest continues after. 019 depends on the
error table from 018-minimal.
