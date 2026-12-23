# Feature Specification: Categorisation quality data — richer analytics, opt-in item-name sharing and a maintainer report

**Feature Branch**: `033-categorisation-quality-data-richer`

**Created**: 2026-12-21

**Status**: Draft

**Input**: GitHub issue #143 "Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report", the research brief (`market-research.md`) and the maintainer's grilling answers (recorded under Clarifications).

## Background

The maintainer cannot see why on-device Categorisation puts Items in the wrong Category, so cannot decide what to fix: the seed grocery dictionary, the 0.50 confidence threshold, the source weights (corrections 1.0, seed 0.7, Category name 0.5) or the model. Today the app records only `accepted`/`corrected`, a confidence bucket and seconds since add, and only for a correction made within 2 minutes in the same session. Items left Uncategorised ("not sure"), voice Items filed on sync, later corrections, and the model and seed versions are not recorded, and no Item name ever leaves the phone, so gaps in the seed dictionary cannot be found.

This feature adds three things: richer anonymous outcome data (phase 1), an opt-in, off-by-default way for a user to share the names of Items Categorisation got wrong or was unsure about (phase 2), and a maintainer report plus guide that turns both into concrete fixes. It does not change how Categorisation works.

## Clarifications

### Session 2026-12-21 (maintainer grilling, authoritative)

- Q: Scope for this feature vs later? → A: Both phases now (richer anonymous analytics; opt-in Item-name sharing to our own API) plus the maintainer report script and guide. Later: actual Categorisation fixes, and a Strike-through-based signal for the overstated "accepted" figure.
- Q: How does the server count distinct senders of a shared Item name with no user id? → A: The server derives a scrambled, daily-rotating hash of the sender's network address (keyed hash with a daily salt), used only to tell senders apart. The raw address is never stored. Accepted trade-off: people on one home Wi-Fi count as one sender.
- Q: Retention for shared Item-name records on our server? → A: 90 days, enforced automatically. Phase 1 GA4 data keeps the Firebase project's existing retention.
- Q: Which events send a shared Item name (opt-in only)? → A: (1) a wrong suggestion the user moved to another Category (from + to); (2) a not-sure Item left Uncategorised that the user later filed (to Category); (3) an Item left Uncategorised and never filed, sent when it is struck through or deleted while still Uncategorised (no "to" Category; outcome `unfiled`).
- Q: How are Item names cleaned before sending? → A: Cleaned for safety only, never for privacy: keep the text the user typed (case, digits, words all kept). Safety cleaning strips control and invisible characters, trims, caps the length at the app's Item name limit (80 characters) and rejects non-text. The server validates the same and never interprets the text; the report escapes it on output so it cannot inject script or spreadsheet formulas. Consequence: raw names may contain personal details, so the opt-in copy, the privacy policy and Play Data Safety must say so; this is added to `RELEASE-CHECKLIST.md` in this change.
- Q: Should the report show Item names sent by fewer than 5 distinct senders? → A: Yes. Show every name, sorted by distinct-sender count. 5 or more senders is a "seen widely" marker, not a filter. (This supersedes the issue's "only once seen N times" rule.)
- Q: Where does the report read phase 1 data from? → A: Our own server. The app sends the phase 1 Categorisation events to the existing `POST /events` endpoint as well as GA4, through the existing offline-safe outbox, only when analytics consent is on. The report reads only our server's data (phase 1 and phase 2). No BigQuery export and no GA4 custom-dimension setup is needed for the report.
- Q: Offline/slow network and backward compatibility? → A: All new events and shared names go through the existing outbox, sent in the background when online, with no user-facing message. A server rejection drops the record (no endless retry). Turning sharing off purges queued shared-name records. Server changes are additive only (a new shared-names endpoint, a new record type on `/events`); installed app versions keep working unchanged; the API deploys before the app.
- Q: What must the feature's device suite prove? → A: One test each for the eight scenarios listed under "Device suite" below.
- Clarify pass (non-interactive, 2026-12-21): the coverage scan found no further ambiguity the answers above settle. Points they leave open (phase 1 server retention, toggle copy/position, per-sender cap, renamed Items, cross-device suggestions, sender counting across days, privacy-policy ownership) are listed under "Open questions" with a proposed default each, not decided here.

## User Scenarios & Testing *(mandatory)*

### User Story 1 — Maintainer sees why Categorisation fails, from anonymous outcome data (Priority: P1)

A user with analytics on (the existing toggle, on by default) adds, files and moves Items as usual. Each Categorisation outcome is recorded anonymously with what decided it (winning source, similarity, margin to the runner-up, exact seed match), which model and seed dictionary versions made it, how the Item arrived (typed or voice-sync), whether it was accepted, corrected, left "not sure" (Uncategorised), or corrected later, including in a later session. Categories are reported by a fixed key for the built-in defaults and as `custom` for anything the user created. The user sees nothing new.

**Why this priority**: It is the base signal for every fix and carries no Item text, so it needs no new consent. It alone answers "which part of Categorisation is failing".

**Independent Test**: With analytics on, add an Item, wait for the outcome, and confirm one outcome record with all fields reaches the local server; leave one Item Uncategorised and confirm `not_sure`; move an Item after restarting the app and confirm `late_correction`.

**Acceptance Scenarios**:

1. **Given** analytics is on, **When** the user adds an Item that is categorised and leaves it alone for the observation window, **Then** an `accepted` outcome is recorded with winning source, similarity rounded to 0.05, top-two margin, exact-seed-match flag, model version, seed dictionary version, add path `typed`, suggested Category key, and bucketed Category and correction counts, and it reaches GA4 and our server.
2. **Given** analytics is on, **When** an added Item scores below the confidence threshold and is left Uncategorised, **Then** a `not_sure` outcome is recorded with its similarity and nearest Category key.
3. **Given** an Item was added and its outcome recorded, **When** the user moves it to another Category at any later time, including after the app was closed and reopened, **Then** a `late_correction` is recorded with the original suggestion's details, the from and to Category keys and the time since add.
4. **Given** an Item was added and the user moves it within the observation window, **Then** a `corrected` outcome is recorded (not `accepted`), as today.
5. **Given** a voice Item added through Alexa reaches the app on sync and is filed on-device, **Then** its outcome is recorded with add path `voice_sync`.
6. **Given** the suggested or chosen Category is one the user created, **Then** it is reported as `custom` and its name never leaves the device.
7. **Given** analytics is off, **Then** no outcome is recorded anywhere (not GA4, not our server, not queued).

---

### User Story 2 — A user opts in to share the names Categorisation got wrong (Priority: P2)

In Settings a user finds "Help improve categorisation", off by default and separate from the analytics toggle, with a plain explanation that the exact Item names they type may be sent and could contain personal details. When they turn it on, the app sends, in the background, the exact typed name of an Item when (1) a wrong suggestion is moved to another Category, (2) a not-sure Item is later filed, or (3) a not-sure Item still Uncategorised leaves by a Strike-through, a Delete, the auto-delete of collected Items or the Delete of its Shopping List. Nothing identifies the user, device, account, household or list. Turning it off stops sending at once and drops anything still queued.

**Why this priority**: Item names are what reveal seed-dictionary gaps, but they are user data, so this is strictly opt-in and comes after the anonymous signal.

**Independent Test**: With sharing off (default), correct an Item and confirm no name reaches the server. Turn sharing on, run each of the three cases and confirm the exact typed name arrives with the right outcome. Queue names offline, turn sharing off, reconnect and confirm none arrive.

**Acceptance Scenarios**:

1. **Given** a fresh install, **Then** "Help improve categorisation" is off, and correcting, filing, striking through or deleting Items sends no Item name.
2. **Given** sharing is on, **When** the user moves a categorised Item to another Category, **Then** one shared-name record with outcome `corrected`, the exact typed name and the from and to Category keys reaches the server.
3. **Given** sharing is on, **When** the user files a not-sure (Uncategorised) Item into a Category, **Then** one record with outcome `not_sure_filed`, the typed name and the to Category key reaches the server.
4. **Given** sharing is on, **When** an Item that is still Uncategorised from a not-sure result gets a Strike-through, a Delete, the auto-delete of collected Items or the Delete of its Shopping List, **Then** one record with outcome `unfiled`, the typed name and no to Category reaches the server.
5. **Given** sharing is on and the device is offline with shared names queued, **When** the user turns sharing off, **Then** the queued shared names are removed and never reach the server.
6. **Given** sharing is on but analytics is off, **Then** shared names are still sent (the toggles are independent), and no phase 1 outcome is sent.
7. **Given** a name containing control or invisible characters, or longer than 80 characters, **Then** the sent name has those characters removed, is trimmed and is at most 80 characters, with the user's case, digits and words kept.

---

### User Story 3 — Maintainer runs one report and knows what to fix (Priority: P3)

The maintainer runs one read-only script against dev, prod or a local server and gets: accepted / corrected / not-sure / late-correction rates overall and by confidence; wrong suggestions by winning source; the default Categories most corrected away from and to; accepted rate by model and seed version (before vs after a fix); and every shared Item name with its from/to Categories, outcome and distinct-sender count, sorted by sender count, with names from 5 or more senders marked "seen widely". A guide explains how to run it and maps each pattern to an action, and states that every fix must pass the emulator accuracy gate before it ships.

**Why this priority**: It turns the data into decisions, but needs phases 1 and 2 to have data in them.

**Independent Test**: Run the report against the local server after the device suite has created outcomes and shared names; confirm each section shows the expected counts and that names are escaped.

**Acceptance Scenarios**:

1. **Given** outcome and shared-name records on the server, **When** the maintainer runs the report for an environment and time range, **Then** it prints each section and writes a machine-readable file, without writing anything to AWS.
2. **Given** a shared name starting with `=`, `+`, `-` or `@`, or containing markup, **Then** the report output shows it as inert text (it cannot run as a spreadsheet formula or script).
3. **Given** two seed dictionary versions in the data, **Then** the report shows the accepted rate for each side by side.
4. **Given** the guide, **Then** a maintainer can map each report pattern to one action and knows the accuracy gate must pass before shipping a fix.

### Edge Cases

- **App killed during the observation window**: the stored suggestion survives; on next start, an Item whose window has passed with no move records `accepted` once.
- **Several moves of the same Item**: only the first move after the suggestion counts as `corrected`/`late_correction` and as a shared name; later moves are the user reorganising, not suggestion quality.
- **Item edited (renamed) after add**: the shared name is the Item's name at the moment of the triggering event; the stored suggestion is kept, since it described the original name. (See Open questions.)
- **Category deleted** while an Item's suggestion is stored: Items move to Uncategorised as today; this move is not a correction and records nothing.
- **A built-in default Category renamed by the user**: still reported by its fixed key (the key comes from the Category's identity, never its current name).
- **Items that existed before this feature**: have no stored suggestion; moving them records nothing (as today).
- **Shared lists**: the stored suggestion lives on this device only; a move made on another member's device records nothing on that device. (See Open questions.)
- **Analytics off mid-window**: pending outcomes are dropped, not sent later.
- **Outbox full (200 records)**: the oldest record is evicted, as today; telemetry never grows storage without bound.
- **Server rejects a record** (validation, too large, unknown type): the record is dropped, no retry.
- **Server temporarily unavailable or throttled**: the record stays queued and is retried on the next flush trigger, up to the outbox's maximum age.
- **Empty or whitespace-only name after cleaning**: nothing is sent.
- **Uncategorised by model failure** (embedder unavailable, similarity 0): recorded as `not_sure` with winning source `none`; the existing error report still fires.

## Requirements *(mandatory)*

### Functional Requirements

**Phase 1 — richer anonymous outcome data**

- **FR-001**: The app MUST record a Categorisation outcome for every Item it categorises at add (typed) and when it files a voice Item on sync, with: outcome (`accepted`, `corrected`, `not_sure`), winning source (`correction`, `seed`, `category_name`, or `none` when Uncategorised with no candidates), top similarity rounded to the nearest 0.05, margin between the top two Categories' scores rounded to 0.05, exact seed match (true/false), model version, seed dictionary version, add path (`typed`, `voice_sync`), suggested Category key, Category count bucket, correction count bucket, app version, and seconds since add.
- **FR-002**: An Item left Uncategorised by Categorisation MUST record `not_sure` at the time of the suggestion, with its similarity and the key of the nearest Category it fell short of.
- **FR-003**: The app MUST store the original suggestion (suggested Category, similarity, margin, winning source, exact-seed flag, versions, add path, time of add, whether the outcome has been recorded) on the Item, so a later move can be attributed across app restarts.
- **FR-004**: The first move of an Item to another Category after its outcome was recorded (as `accepted` or `not_sure`) MUST record `late_correction` with the stored suggestion's fields, from and to Category keys and seconds since add. A move within the observation window MUST record `corrected` (existing behaviour). Later moves of the same Item MUST record nothing.
- **FR-005**: Category keys MUST be a fixed key derived from the Category's identity for the nine built-in default Categories plus Uncategorised (`produce`, `dairy`, `bakery`, `meat_and_fish`, `tinned_and_jarred`, `frozen`, `drinks`, `snacks`, `household`, `uncategorised`), and `custom` for every user-created Category. A Category's name MUST never be sent in phase 1.
- **FR-006**: Count buckets MUST be: Categories `1-5`, `6-10`, `11-20`, `21+`; stored corrections `0`, `1-10`, `11-50`, `51-200`, `201+`.
- **FR-007**: Phase 1 outcomes MUST be sent to GA4 (existing `categorisation_outcome` event, extended; new `late_correction` event) and to our server as a new record type through the existing outbox, both only while analytics consent is on. Existing GA4 parameter names and the confidence bucket MUST keep their meaning so historical data stays comparable.
- **FR-008**: Phase 1 records MUST NOT contain any Item name, Category name, user, account, device, household or list identifier.
- **FR-009**: Model and seed dictionary versions MUST change whenever the shipped model or seed dictionary changes, without relying on someone remembering to bump them by hand.

**Phase 2 — opt-in Item-name sharing**

- **FR-010**: Settings MUST offer a "Help improve categorisation" toggle, off by default, independent of the analytics toggle, with plain-language copy stating that the exact Item names typed may be sent, that they could contain personal details, what they are used for, and that nothing identifies the user.
- **FR-011**: While sharing is on, the app MUST send one shared-name record for: (1) the first move of a categorised Item to another Category (outcome `corrected`, from and to keys); (2) the first filing of a not-sure Item into a Category (outcome `not_sure_filed`, to key); (3) a Strike-through, a Delete, the auto-delete of collected Items or the Delete of its Shopping List, for a not-sure Item still Uncategorised and never filed (outcome `unfiled`, no to key). Each record carries the cleaned name, similarity (0.05), winning source, model and seed versions, add path and app version.
- **FR-012**: Names MUST be cleaned for safety only: remove control and invisible (zero-width, bidi-control) characters, trim, cap at 80 characters; keep case, digits and words. An empty result MUST send nothing.
- **FR-013**: Shared-name records MUST NOT contain any user, account, device, household or list identifier, and MUST NOT be sent while sharing is off.
- **FR-014**: Turning sharing off MUST stop new shared-name records immediately and remove every shared-name record still queued on the device.
- **FR-015**: The server MUST accept shared-name records on a new endpoint, validate them the same way (type, lengths, allowed characters, closed value sets), store them as plain text without interpreting them, and reject anything else.
- **FR-016**: The server MUST store, with each shared-name record, a sender hash derived from the request's network address with a salt that changes every UTC day; it MUST NOT store the address itself, and the salt for a past day MUST become unrecoverable after that day so hashes cannot be recomputed later.
- **FR-017**: The server MUST limit how many shared-name records one sender (by daily sender hash) can store per day, and the new route MUST be throttled like `/events`.
- **FR-018**: Shared-name records and phase 1 records on our server MUST be deleted automatically after their retention period (90 days for shared names; phase 1 per Open question 1).
- **FR-019**: Categorisation MUST still run fully on-device; neither phase may add a network call to the add, file or move path.

**Server routing and monitoring**

- **FR-020**: The new phase 1 record type on `/events` MUST be stored for the report and MUST NOT be treated as a client error: it must not be written as an error log line, counted by the client-error alarm, stored in the error table, or picked up by the error scan and issue filer.

**Report and guide**

- **FR-021**: A read-only report script MUST produce, for a chosen environment (`local`, `dev`, `prod`) and time range: outcome rates overall and by confidence bucket; wrong suggestions (`corrected` + `late_correction`) by winning source; default Category keys most corrected away from and to; accepted rate by model and seed version; not-sure Items later filed, by to Category; and every shared name with from/to keys, outcome and distinct-sender count, sorted by sender count, names with 5 or more senders marked "seen widely". It MUST write a machine-readable output file and print a readable summary.
- **FR-022**: The report MUST escape every shared name on output so it cannot run as script or as a spreadsheet formula.
- **FR-023**: `docs/CATEGORISATION-IMPROVEMENT.md` MUST explain how to run the report and give a pattern → action guide (high-confidence corrections → wrong seed entries; many not-sure later filed into one Category → threshold too high or missing seed words; wrong suggestions driven by Category name → lower that weight or add seed words; wrong across all sources → evaluate another model), and state that every fix must pass the emulator accuracy gate before shipping.
- **FR-024**: `RELEASE-CHECKLIST.md` MUST gain items for: the opt-in copy, the privacy policy and the Play Data Safety form disclosing that opted-in users' exact Item names (which may contain personal details) are sent to our server and kept 90 days; and the maintainer-run infrastructure apply for the new storage before the API deploy.
- **FR-025**: Principle IV MUST be amended (MINOR version bump, written rationale, maintainer approval) before phase 2 ships, because it currently says items never leave the device except via sharing or designation. The amendment records: phase 2 is opt-in user data leaving the device for a non-sync reason; it is justified against Principle IV because it is off by default, needs an explicit action, carries no identifier, and Categorisation stays on-device.

### Key Entities

- **Stored suggestion (on an Item, device only)**: what Categorisation suggested when the Item was added or filed on sync — suggested Category, similarity, margin, winning source, exact-seed flag, model and seed versions, add path, time of add, and whether the outcome and first move have been recorded.
- **Categorisation outcome record**: one phase 1 observation — outcome, winning source, similarity, margin, exact-seed flag, versions, add path, from/to Category keys, count buckets, seconds since add, app version. No names, no identifiers.
- **Shared-name record**: one opted-in observation — cleaned Item name, outcome (`corrected`, `not_sure_filed`, `unfiled`), from/to Category keys, similarity, winning source, versions, add path, app version; on the server also the daily sender hash, the day received and an expiry.
- **Daily sender salt (server only)**: a random value for one UTC day, used only to compute sender hashes, and discarded after the day.
- **Category key**: the fixed key of a built-in default Category, `uncategorised`, or `custom`.

## Device suite, backward compatibility and network behaviour *(mandatory)*

### Device suite

The feature's own device suite is `src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart`, run on the `FoodManager_API35` emulator against this branch's API run locally in Development. It has one test per `quickstart.md` scenario and joins the regression suite that Feature Factory runs in full:

1. Analytics on: adding an Item records a phase 1 outcome with winning source, similarity and versions that reaches the local server.
2. An Item left Uncategorised records `not_sure`.
3. Moving an Item records a correction, including after an app restart (`late_correction`).
4. Sharing off (default): no Item name reaches the server.
5. Sharing on: each of the three cases sends the exact typed name.
6. Offline: records queue and arrive when back online.
7. Turning sharing off purges queued names.
8. The report script against the local server shows outcomes and names with sender counts.

### Backward compatibility (live app version)

Server changes are additive only: one new endpoint for shared names, one new record type accepted on the existing `POST /events`, and new storage. The `/events` contract (request shape, status codes, limits) for existing record types is unchanged, so currently installed app versions keep working with no change and keep sending error reports exactly as today. The API (and its storage) deploys before the app; an app build with this feature talking to an older API would get its new records rejected and dropped (no retry), never an error shown to the user. Items saved by older app versions have no stored suggestion and load unchanged; new Item fields are optional and ignored by older builds.

### No or slow network

Every new record goes through the existing on-device outbox, written immediately with no network dependency and sent in the background when online (on resume, on a timer and after capture). Nothing is shown to the user and nothing in the add, file, move, Strike-through or Delete path waits for the network. Connectivity failures and timeouts leave records queued for the next flush and are not reported as errors; a server rejection drops the record; the outbox's size cap and maximum record age bound storage during long offline periods. Turning sharing off removes queued shared names even while offline.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With one command the maintainer gets every report section for a chosen environment and period, in under 2 minutes for 90 days of data.
- **SC-002**: 100% of outcomes recorded with analytics on carry winning source, similarity, model version and seed version; corrections made after an app restart are attributed (0 lost because the session ended).
- **SC-003**: 0 Item names, Category names or identifiers appear in phase 1 data; 0 Item names leave a device whose sharing toggle is off (proved by device-suite tests 4 and 7).
- **SC-004**: 0 user-visible messages or delays caused by telemetry with no or slow network; queued records arrive once back online.
- **SC-005**: 0 new client-error alarms or auto-filed issues caused by the new record types.
- **SC-006**: After a seed or threshold fix ships, the report shows the accepted rate for the old and new versions side by side.

## Assumptions

- The observation window stays 2 minutes (spec 018).
- Only the first move after a suggestion is a quality signal; later moves are reorganising.
- Model and seed versions are short content fingerprints generated by the existing categorisation tooling, not hand-maintained numbers.
- Phase 1 server data is used only by the report; GA4 keeps receiving the same events for dashboards.
- Sender counts are per day: the same person sending the same name on different days counts once per day (a consequence of the daily salt). People on one network count as one sender.
- Small user numbers mean early figures are hints, not proof; the guide says so.

## Out of scope

- Any change to Categorisation itself (seed entries, threshold, weights, model).
- A Strike-through-based signal for "accepted" being overstated.
- BigQuery export or GA4 custom-dimension registration.
- Syncing the stored suggestion between members of a shared list.

## Open questions

None. All eight were decided at Gate 2 (maintainer: "Accepting all eight proposed defaults in the Gate 2 summary").

### Decided at Gate 2

1. **Phase 1 server retention**: outcome records are kept 90 days, the same as shared names.
2. **Toggle copy and position**: "Help improve categorisation" is a `SwitchListTile` directly under the analytics toggle (the privacy card on the About page, where that toggle lives), with the copy: "Send the exact names of items we put in the wrong category, or weren't sure about. Names may include anything you type, so leave this off if your list has personal details. Nothing identifies you. Kept for 90 days." That is the wording decided at Gate 2. Review rounds 1 and 2 revised it, to say whose names are sent (including Items added earlier or by voice, and others' on a shared list) and what for; the revised wording awaits the maintainer's approval at PR review. It is now: "Sends us the exact names of items that were sorted wrongly or not sorted, to improve sorting. This includes items added earlier or by voice, and names that others on a shared list typed or said. Names are sent as written, so leave this off if your list has personal details. Nothing identifies you. Kept for 90 days."
3. **Per-sender daily cap**: 200 shared names per sender per day.
4. **Renamed Items**: the shared name is the Item's current name.
5. **Shared lists across devices**: late corrections across devices are a follow-up.
6. **Sender counting across days**: "distinct senders" over a period is counted as "sender-days", and the report labels it so.
7. **Constitution amendment**: the maintainer approves the Principle IV wording at PR review.
8. **Privacy policy**: updated before the app build with the toggle ships, tracked in `RELEASE-CHECKLIST.md`.
