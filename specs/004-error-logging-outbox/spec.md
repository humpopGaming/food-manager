# Feature Specification: Error Event Logging & Offline Outbox

**Feature Branch**: `004-error-logging-outbox`

**Created**: 2026-07-18

**Status**: Draft

**Input**: User description: "Server (FoodManager.Api) captures unhandled exceptions and logs them as structured events, including failures inside the Alexa/Google webhook handlers. A generic events endpoint (POST /events or similar) accepts a type + payload and persists it server-side, so future event types (e.g. corrections-review) reuse it without a new endpoint. Flutter client captures unhandled exceptions/errors on-device. Client errors are written to a local offline outbox immediately — capture never depends on network availability. The outbox automatically flushes queued events to the server when connectivity is available, with retry on failure. The outbox is built generically (an ordered queue of pending outbound records), not error-specific, so List Sharing can extend it rather than build a second one. Out of scope: any admin UI/dashboard for reviewing logged errors; alerting/notifications on error volume."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Server captures every unhandled failure, including in voice-assistant handlers (Priority: P1)

Today, when the server hits an unhandled exception — including inside the Alexa or Google voice-assistant webhook handlers — there is no durable record of what happened. A maintainer investigating a report of "the app didn't work" or "Alexa didn't add my item" has nothing to look at. This story ensures every unhandled server-side failure is captured as a structured, persisted event, so the failure is diagnosable after the fact.

**Why this priority**: Without server-side capture, there is no foundation for diagnosing production issues at all — this is the base capability everything else builds on.

**Independent Test**: Trigger an unhandled exception in an API request handler (including a webhook handler) and verify a structured event record is persisted with enough detail (type, timestamp, source, error detail) to identify what failed, and that the caller still receives an appropriate error response rather than the server crashing.

**Acceptance Scenarios**:

1. **Given** the server is running, **When** an unhandled exception occurs while processing a request, **Then** a structured event describing the failure is persisted and the request still completes with an appropriate error response to the caller.
2. **Given** a voice-assistant webhook request (Alexa or Google) is being processed, **When** an unhandled exception occurs inside that handler, **Then** the failure is captured as a structured event in the same way as any other unhandled server exception.
3. **Given** an unhandled exception has just been captured, **When** the persistence step for that captured event itself fails, **Then** the server does not crash or repeatedly fail in a loop as a result.

---

### User Story 2 - Client captures on-device errors without ever depending on connectivity (Priority: P1)

The Flutter app runs disconnected much of the time by design (local-first shopping list). When something goes wrong on a user's device, that failure needs to be captured the instant it happens — regardless of whether the device currently has network access — and it needs to reach the server eventually without the user having to do anything.

**Why this priority**: On-device failures are invisible today, and since the app is designed to work fully offline, capture must never be gated on connectivity or those failures are lost entirely. This is equally foundational to Story 1.

**Independent Test**: With the device offline, trigger a client-side unhandled error and verify it is written to a local, durable queue immediately. Then restore connectivity and verify the queued record is delivered to the server without further user action.

**Acceptance Scenarios**:

1. **Given** the device has no network connectivity, **When** an unhandled error occurs on-device, **Then** the error is written to a local outbox immediately, with no dependency on the network call succeeding.
2. **Given** one or more error records are queued in the local outbox, **When** the device regains network connectivity, **Then** the outbox automatically attempts to send the queued records to the server without requiring user action.
3. **Given** an outbox flush attempt to the server fails (e.g., transient server or network error), **When** the failure occurs, **Then** the record remains queued and is retried, rather than being dropped.
4. **Given** the server has confirmed successful receipt of a queued record, **When** that confirmation is received, **Then** the record is removed from the local outbox so it is not resent.

---

### User Story 3 - Event pipeline and outbox are reusable, not error-specific (Priority: P3)

Beyond error logging, the project already anticipates other event types (e.g., a future "corrections-review" event) and other features that need to reliably deliver queued records from the client to the server (e.g., the planned List Sharing feature). Rather than building single-purpose plumbing for errors and rebuilding it again later, the events endpoint and the client outbox are built as generic mechanisms from the start.

**Why this priority**: This doesn't deliver user-visible value on its own — it's a design constraint that keeps future features (already on the roadmap) from having to duplicate this plumbing. It matters, but only once Stories 1 and 2 exist to prove the mechanism out.

**Independent Test**: Submit an event of a type other than an error (e.g., a placeholder "corrections-review" type) through the same server endpoint and verify it is accepted and persisted without requiring a new endpoint. Separately, verify a non-error record can be queued through the same client outbox mechanism used for errors.

**Acceptance Scenarios**:

1. **Given** the server's events endpoint exists to support error events, **When** a request is submitted with a different, previously-unused event type and a payload, **Then** the server accepts and persists it without any endpoint changes.
2. **Given** the client outbox exists to queue error records, **When** a non-error record type is enqueued, **Then** the outbox queues, flushes, and retries it the same way it does for error records.

---

### Edge Cases

- What happens when a device stays offline for a very long time and the local outbox grows large — is there a limit, or does it grow indefinitely until connectivity returns?
- What happens if the same on-device error repeats rapidly (e.g., an error in a loop) — does the outbox fill with near-duplicate records?
- What happens if the on-device storage used for the outbox is full or unwritable when an error is captured?
- What happens if the server's generic events endpoint receives a malformed submission (missing type or payload)? It must be rejected without the server crashing.
- What happens if the client is mid-flush (records in flight) when the app is terminated — are those records safely still queued on next launch, or lost?
- What happens if the server successfully persists an event but the confirmation response to the client is lost — could the same record be delivered and persisted twice?

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Server MUST capture unhandled exceptions occurring anywhere in its request-handling pipeline, including within the Alexa and Google voice-assistant webhook handlers, without allowing the exception to crash the server process.
- **FR-002**: Server MUST persist each captured unhandled exception as a structured event record containing, at minimum, an event type, a timestamp, and enough error detail to identify what failed and where.
- **FR-003**: Server MUST expose a single generic endpoint that accepts an event type and a payload and persists it as an event record, such that a new event type can be introduced without adding a new endpoint.
- **FR-004**: Server MUST reject malformed submissions to the events endpoint (e.g., missing type or payload) with an appropriate error response, without crashing.
- **FR-005**: A failure while capturing or persisting an event MUST NOT itself crash the server or cascade into repeated failures.
- **FR-006**: Flutter client MUST capture unhandled exceptions/errors occurring on-device.
- **FR-007**: Client MUST write each captured error to a local, on-device outbox immediately at the time of capture, with no dependency on network connectivity being available.
- **FR-008**: Client outbox MUST be implemented as a generic, ordered queue of pending outbound records — not specific to error events — so other record types (e.g., a future List Sharing sync operation) can reuse the same queue.
- **FR-009**: Client MUST automatically attempt to flush queued outbox records to the server whenever network connectivity is available, without requiring user action.
- **FR-010**: Client MUST retry a failed flush attempt rather than discarding the queued record.
- **FR-011**: Client MUST remove a record from the outbox only after receiving confirmation that the server has successfully received it.
- **FR-012**: Error capture and outbox flushing MUST NOT block or introduce noticeable delay to the user's core shopping-list workflow.
- **FR-013**: Client-captured error payloads MUST include user-entered content when it is directly relevant to explaining the crash (e.g., the shopping list item or category being processed at the time of failure), together with relevant device details (e.g., device model, OS version, app version) to aid diagnosis.
- **FR-014**: The local outbox MUST be bounded by a fixed maximum size/age while offline; once that bound is reached, the outbox MUST evict the oldest queued records first to make room for new ones, so on-device storage cannot grow without limit.
- **FR-015**: Persisted server-side event records MUST be retained per the retention policy of the server-side telemetry store (Azure Application Insights default: 90 days, configurable up to 730); indefinite retention is not required, and a custom retention/export mechanism is explicitly out of scope here (no admin UI exists to manage one yet).

### Key Entities

- **Logged Event**: A structured record persisted server-side describing something that happened — initially an unhandled server exception or a delivered client error, later potentially other types (e.g., corrections-review). Carries an event type, a timestamp, a source/origin, and a payload with type-specific detail.
- **Outbox Record**: A pending record queued on-device awaiting delivery to the server. Carries a record type (initially "client error"), a payload, a captured timestamp, and delivery/retry state. Ordered so records are processed in the sequence they were captured.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of unhandled server-side exceptions, including those raised inside voice-assistant webhook handlers, result in a persisted structured event record instead of an unrecorded failure.
- **SC-002**: 100% of unhandled client-side errors captured while the device is offline are retained locally and are not lost due to lack of connectivity at the moment of capture.
- **SC-003**: Once connectivity is restored, previously queued client error records are delivered to the server without any user action, under normal network conditions.
- **SC-004**: Error capture and outbox flushing add no perceptible delay to normal shopping-list interactions (add/edit/check off/delete items).
- **SC-005**: A new event type can be introduced to the pipeline (e.g., a future corrections-review event) without adding a new server endpoint.

## Assumptions

- The server already serves requests over a transport with adequate security (e.g., HTTPS) for submitting event payloads; this feature does not introduce new transport-security requirements.
- Sending diagnostic/error events to the server is treated as operational telemetry, not as "sharing" a shopping list — it is independent of the local-first, opt-in-sync principle that governs shopping list data.
- "Connectivity available" is determined using the device's standard network status; no custom connectivity-detection mechanism is assumed.
- The corrections-review event type and the List Sharing feature referenced as future consumers of this pipeline are out of scope for this feature and are not implemented here — this feature only ensures the events endpoint and outbox are generic enough to support them later.
- No existing error-logging mechanism exists today to migrate from; this is net-new capability on both server and client.
- Because captured error payloads may include user-entered content (e.g., item/category text) and device details, logged events are treated with the same data sensitivity as other user data collected by the app, subject to the server-side telemetry store's retention policy (FR-015).
- Server-side logged events are sent to Azure Application Insights (see plan.md/research.md for rationale) rather than persisted in a local file or embedded database; this is a deliberate exception to this project's usual "follow the existing JSON/SQLite storage convention" default, justified by App Insights providing querying and a review surface (KQL, Azure Portal) that this feature would otherwise have to build and that is explicitly out of scope (no admin UI). The client-side outbox remains local, JSON-file-backed storage, unchanged — capture must still never depend on connectivity (FR-007), which rules out any server-side store as the client's queue.
