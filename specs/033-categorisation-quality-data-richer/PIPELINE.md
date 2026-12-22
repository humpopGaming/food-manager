# Pipeline — #143 Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | verify |
| **State** | BLOCKED since 2026-12-22 22:37 UTC |
| **Why** | the change touches infra/, which the factory never applies ([details](#2026-12-22-2237-utc--verify--blocked)) |
| **Next** | review the plan and apply it to dev yourself (infra/, backend-dev.hcl, dev.tfvars); then run /feature-factory 143 and say it is applied |
| **Device-test lock** | not held |
| **Links** | [issue #143](https://github.com/humpopGaming/food-manager/issues/143) · [research](market-research.md) · [spec](spec.md) · [plan](plan.md) · [tasks](tasks.md) |

## Gate decisions

| Gate | Decision | By | Notes | Link |
|---|---|---|---|---|
| 1 | /go | @humpopGaming |  | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7926777495) |
| 2 | /go | @humpopGaming | Accepting all eight proposed defaults in the Gate 2 summary. | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7968143509) |

## Fix loop

No findings yet.

## Timeline

### 2026-12-19 12:54 UTC — research · started

Feature Factory started on issue #143: Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

### 2026-12-20 08:10 UTC — research · step

Brief written: BUILD, 4 pages fetched

### 2026-12-20 08:10 UTC — research · done

research complete

### 2026-12-21 21:15 UTC — research · gate

/go by @humpopGaming

### 2026-12-21 21:16 UTC — spec · qa

Q: Scope for this feature vs later? A: Both phases now (richer anonymous GA4 analytics, opt-in item-name sharing to our own API) plus the maintainer report script and guide. Later: actual categorisation fixes, a strike-through-based signal for overstated 'accepted'. (Maintainer, in chat 2026-12-19.)

### 2026-12-21 21:24 UTC — spec · qa

Q: How does the server count distinct senders of a shared item name (no user id)? A: Server derives a scrambled, daily-rotating hash of the sender's IP (HMAC with a daily salt), used only to tell senders apart; the raw IP is never stored. An item name appears in the maintainer report only once 5 distinct senders have sent it. Accepted trade-off: people on one home Wi-Fi count as one sender.

### 2026-12-21 21:27 UTC — spec · qa

Q: Retention for shared item-name records on our server? A: 90 days, enforced automatically (DynamoDB TTL). Phase 1 GA4 data keeps the Firebase project's existing retention.

### 2026-12-21 21:52 UTC — spec · qa

Q: Which events send a shared item name (opt-in only)? A: (1) a wrong suggestion the user moved to another category (from + to); (2) a not-sure Item left Uncategorised that the user later filed (to category); and (3) an Item left Uncategorised and never filed, sent when it is struck through or deleted while still Uncategorised (no 'to' category, outcome unfiled).

### 2026-12-21 21:56 UTC — spec · qa

Q: How are item names cleaned before sending? A: Cleaned for safety only, never for privacy: keep the text the user typed (case, digits, words all kept) so the maintainer sees exactly what caused the issue. Safety cleaning: strip control and invisible characters, trim, cap length at the app's Item name limit, reject non-text; the server validates the same and never interprets the text; the report escapes it on output so it cannot inject script or spreadsheet formulas. Consequence: raw names may contain personal details, so the opt-in copy, privacy policy and Play Data Safety must say so (RELEASE-CHECKLIST item).

### 2026-12-21 22:44 UTC — spec · qa

Q: Should the report show item names sent by fewer than 5 distinct senders? A: Yes - show every name, sorted by distinct-sender count; 5+ senders is a 'seen widely' marker, not a filter. (Supersedes the filtering part of Q1; the daily hashed-IP sender counting stays.)

### 2026-12-21 23:03 UTC — spec · qa

Q: Where does the report read phase 1 (outcome) data from? A: Our own server. The app sends the phase 1 categorisation events to the existing POST /events endpoint as well as GA4, via the existing offline-safe outbox, only when analytics consent is on. The report script reads only our server's data (phase 1 + phase 2); no BigQuery export and no GA4 custom-dimension setup needed for the report.

### 2026-12-21 23:04 UTC — spec · qa

Q: Offline/slow network and backward compatibility? A: All new events and shared names go through the existing outbox, sent in the background when online; no user-facing message; a server rejection drops the record (no endless retry); turning sharing off purges queued shared-name records. Server changes are additive only (new shared-names endpoint, new record type on /events); currently installed app versions keep working unchanged and simply don't send the new data; API deploys before the app.

### 2026-12-21 23:06 UTC — spec · qa

Q: What must the feature's device suite prove? A: One test each: (1) analytics on: adding an Item records a phase 1 event with source/score/versions that reaches the server; (2) Item left Uncategorised records not_sure; (3) recategorising records a correction, including after app restart (late_correction); (4) sharing off (default): no item name reaches the server; (5) sharing on: each of the three cases sends the exact typed name; (6) offline: records queue and arrive when back online; (7) turning sharing off purges queued names; (8) the report script against the local server shows outcomes and names with sender counts.

### 2026-12-21 23:15 UTC — spec · done

spec complete

### 2026-12-22 21:21 UTC — spec · gate

/go by @humpopGaming: Accepting all eight proposed defaults in the Gate 2 summary.

### 2026-12-22 22:36 UTC — code · step

33 of 34 tasks done (T034 device run is the verify stage), feature suite src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart

### 2026-12-22 22:36 UTC — code · done

code complete

### 2026-12-22 22:37 UTC — verify · blocked

the change touches infra/, which the factory never applies
