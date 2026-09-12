# Program: MVP Test-Readiness & Polish

**Created**: 2026-09-10

**Status**: Active — specs 014–019

**Owner decisions captured**: grilling session 2026-09-10 (see [Decisions Log](#decisions-log) below)

This program takes the working MVP to a state where an external tester cohort produces
useful signal. It is six specs, executed **sequentially on `main`** (owner decision — no
parallel worktrees this round):

| Spec | Workstream | Source items | Blocks tester invite? |
|------|-----------|--------------|----------------------|
| [014-mvp-polish](014-mvp-polish/spec.md) | Craft / perceived quality | (prior list) | P1 items: yes |
| [015-shopping-list-interaction](015-shopping-list-interaction/spec.md) | A | 1, 3, 4 | **Yes** |
| [016-sharing-completion](016-sharing-completion/spec.md) | B | 2, 5, 6, 7 | **Yes** |
| [017-alexa-voice-path](017-alexa-voice-path/spec.md) | C | 8 | **Yes** (diagnose first) |
| [018-analytics-error-visibility](018-analytics-error-visibility/spec.md) | D | 12, 9 (logging half) | **Minimal slice: yes** |
| [019-autonomous-bug-ops](019-autonomous-bug-ops/spec.md) | E | 9 (watcher), 10, 11 | No — after D + Flutter CI |

## Execution order

```
015 (A)  →  016 (B)  →  017 (C)  →  018-minimal  →  ┃ INVITE TESTERS ┃  →  018-rest  →  019 (E)
                                                     also land: 014 P1,
                                                     item 1 (in 015),
                                                     item 6 (in 016)
```

**018-minimal** (before invite): the CloudWatch + DynamoDB error sink that fixes the
silent-drop bug, plus the four priority analytics events. **018-rest** (after invite):
categorisation-outcome telemetry, funnel refinement, any dashboards.

## Decisions Log

Every resolved question from the 2026-09-10 grilling. Specs 015–019 embed these; this is
the consolidated index so nothing is lost if a spec is rewritten.

### Cross-cutting

- **Execution**: sequential on `main`, one spec at a time. Order above.
- **Tester invite point**: after 017 + 018-minimal. 014-P1 items land in the same window.
- **Spec 014 stays craft-only**; items that add capability/backend are 015–019, not 014.
- **`DESIGN.md` is the visual source of truth** (supersedes the `766524e8` prototype).
- **CLAUDE.md is stale on navigation** — it says "fixed 3-tab bottom NavigationBar +
  IndexedStack"; `main.dart` is actually "a single `Navigator` stack rooted at Lists
  Home (FR-014), replacing the old fixed 3-tab bottom navigation". Specs 014 (P3-1/P3-2)
  and any nav-touching work follow `main.dart`, and CLAUDE.md should be corrected.

### 015 — Shopping-list interaction (items 1, 3, 4)

- **Item 1** is a stale-state bug: reordering categories in Manage Categories does not
  reflect on the shopping list on return (`shopping_list_page` reads `categoryOrder`
  once in `_load()` and never re-reads after the Manage Categories route pops). Fix:
  reload category order on return / make it listenable. Repro confirmed: categories
  A,B,C → drag A to bottom in Manage Categories → back to list still shows A,B,C.
- **Item 3**: add a category dropdown to the **existing** `FmEditItemSheet` (opened on
  double-tap). The current single name field becomes a row: `[category ▾] [name]`,
  dropdown immediately before the name.
  - Dropdown lists **existing categories only**. Creating categories stays in Manage
    Categories. No inline "＋ New category".
  - Changing the dropdown **recategorises the item** and **records a `CategoryCorrection`**
    (same as drag-to-recategorise, `shopping_list_page.dart:~502`), only when the
    category actually changed.
  - Since categories are global (every category is already in every list's
    `categoryOrder`, just hidden when empty), a full dropdown inherently fixes "can't
    move to a category not on the list".
  - **Produce a Flutter mock of this field split before building** — the one genuinely
    new layout problem (dropdown + text field in one row at 200% font scale, narrow
    phone).
- **Item 4**: quantity at add-time. `ShoppingItem.quantity`/`unit` already exist
  (client `double?`; server `decimal? Quantity` + `string? Unit`) — **no model change**.
  - **Minimum 1, default 1, always show the quantity on the row** (including "1").
  - Whole numbers only. `−` disabled at 1, no upper cap. Manual entry coerced to whole
    number ≥ 1 (empty/"0"/junk snaps to 1).
  - Rework `FmAddItemBar` to the owner's Add Bar spec (pasted 2026-09-10, written for
    native Android + a Compose fallback — translate the **intent** to Flutter, do not
    port XML):
    - 72dp bar, 13/10 padding, 10dp gaps, 1dp top hairline, **anchored above the
      keyboard** (also satisfies 014 P1-1).
    - Name field: filled, `bgHairline`, 10dp radius, no stroke, flexible width, 52dp min
      height, capitalise words, IME "done", single line, "Add an item" placeholder.
    - Quantity field: fixed 96×52, "Quantity" hint, number-only, centre-aligned,
      **normal type stack (NOT mono — owner overrode the pasted spec's JetBrains Mono)**,
      tabular figures if available. 30dp two-chevron stepper column overlaying the right
      edge + 1dp divider.
    - Add button: icon-only, 52×52, 10dp radius, 24dp icon.
    - State keyed to "name field has text": quantity field `0.5→1` opacity + enabled,
      steppers enabled, add button enabled, 150ms transition. Theme tokens, not literals.
    - Sub-48dp stepper tap targets accepted by owner; use a larger hit area than the
      visual where cheap.
  - **Alexa quantity already works** server-side (`AlexaController` lines ~160–162 parse
    the `quantity` slot). No change needed for the voice path here.
- **Design process for 015**: `DESIGN.md` + existing component patterns +
  screenshot-for-approval before merge is enough for item 4 and the icons; **item 3 gets
  a mock first**.

### 016 — Sharing completion (items 2, 5, 6, 7)

- Server sharing model today: a **household** + **memberships**; a member is identified
  only by a **device id** + an owner-assigned **Label** (set at invite time). No email,
  no Google identity for members. Invites already carry `ExpiresAt` and are **single-use**.
- **Item 2**: add "Share list" to the shopping-list AppBar overflow menu, **owner-only**.
  Keep it in the Lists Home actions sheet too.
- **Item 5 — collaborators sheet**:
  - Wire the existing `FmCollaboratorsSheet` (finished component, spec 008) to real data.
  - Row content = **Label only** (option (a)); owner row gets an "Owner" tag; `joinedAt`
    as muted text. No email/name — not available server-side.
  - **New endpoint**: `GET /households/{id}/members` → `[{deviceId, label, isOwner, joinedAt}]`.
  - **Remove**: **owner-only removes others**. **Any member can remove themselves**
    (leave a list they joined). Owner cannot leave while other members exist (blocked
    with a message — transfer/delete is out of scope).
  - **New endpoint**: `DELETE /households/{id}/members/{deviceId}` authorised by caller
    `deviceId` (caller == target always allowed; caller == owner may remove anyone else).
  - **Removed/left device experience: silent** — the shared list is just removed from
    their Lists Home. No toast. (Owner decision — overrides the earlier one-time-toast
    recommendation.)
  - **Non-owners cannot generate invites** — sharing is owner-only. `GenerateInvite`
    must now **enforce owner-only** server-side (currently allows any member).
- **Item 6**: the share control uses a **share icon** (`Icons.ios_share` / `Icons.share`).
- **Icon visibility**:
  - **Share icon**: always present (owner only, per item 2).
  - **Collaborators (people) icon**: shown **only when the list has ≥ 1 member besides
    the owner**. Placed on **both** the shopping-list AppBar **and** the Lists Home list
    row (so a user sees a list is shared without opening it).
- **Item 7**: dead invite-code cleanup via **DynamoDB native TTL** (option (a) — matches
  the existing `AuthorizationCode` pattern, `infra/dynamodb.tf:72`). No scheduled Lambda.
  - Add an `ExpiresAtEpoch` (unix seconds) attribute to the invite item.
  - Unredeemed: TTL = `ExpiresAt`. Redeemed: TTL = `redeemedAt + 7 days` (keeps
    "already used" errors accurate for a week, then the row is gone).
  - Small data-model + Terraform change only.

### 017 — Alexa voice path (item 8)

- **Symptom**: "Alexa, ask Food Manager to add milk" → Alexa says "I've added milk to
  your shopping list" **but the item lands on Amazon's own native shopping list, not the
  Food Manager list**. The skill is not handling the request; Alexa is falling back to
  its first-party shopping-list feature (whose confirmation sentence is nearly identical
  to `AlexaController.cs:96`'s, which is why it's easy to miss).
- **Context**: owner previously tested on the **dev** skill (where the *"milk my"*
  slot-capture bug was seen — proof the skill was invoked then); now on the **live**
  skill + the internal-testing Play build, where the voice path has likely **never**
  worked end-to-end. Live skill shows enabled + account-linked (proves OAuth only).
  Alexa app language = English (UK), which matches the shipped `en-GB` interaction model.
- **First task: live device-debug session** (owner has authorised device control; this
  is maintainer-run per the definition of done). Candidate causes, in likely order:
  1. Interaction model never deployed to the **live** skill stage (only *development*).
  2. Live skill endpoint points at a stale/dev Lambda ARN, or the prod `AlexaLambda`
     isn't deployed.
  3. Prod `AlexaLambda` erroring at runtime → Alexa falls back.
  4. Skill distribution still in "Development" stage → invocation only resolves for the
     dev Amazon account.
- **Then: scope-(b) interaction-model quality pass**:
  - Add **carrier-phrase utterance samples** so `{item}` is bounded — e.g. "add {item}
    to my shopping list", "add {item} to the list", "put {item} on the list", plural
    forms, and the `{quantity}`/`{unit}` variants.
  - Apply the same carrier-phrase fix to **`EditItemIntent`** and **`DeleteItemIntent`**.
  - Expand the `ItemName` slot sample values.
  - Add a "what's on my list" query intent.
  - Tidy confirmation wording to speak the **resolved** item + quantity (e.g. "Added 2
    milk").
- Requires the real-device Alexa check per definition-of-done.

### 018 — Analytics & error visibility (items 12, 9 logging half)

- **Analytics backend**: **stay on GA4** (Firebase Analytics, already wired &
  consent-gated), but **build the event taxonomy behind the existing `AnalyticsSink`
  interface** so the backend is swappable later (option (c)). No PostHog now — YAGNI
  until GA4 is proven insufficient on real tester data.
- **Consent & privacy** (unchanged from spec 012, constitution v2.1.0 carve-out — no new
  amendment needed):
  - **One toggle** governs everything: connect funnel + new core-loop events +
    Crashlytics (from 014 P1-5). No granular per-category opt-outs.
  - **Never logged**: item names, category names, list names, notes, quantity values,
    email, account id, Google identity, invite codes.
  - **Allowed**: event names + counts, durations, screen names, categorisation
    **outcome** metadata (accepted / corrected, confidence bucket — never the item or
    category string), item **count** on a list, number of categories, list-is-shared
    (bool), error codes.
  - Disclosure copy updated once to cover "usage patterns and crash diagnostics", shown
    the same non-blocking way.
- **Event taxonomy priorities** (in order): (2) **categorisation quality** — % of AI
  suggestions corrected, how soon, which categories by count, "uncategorised" rate;
  (3) **onboarding drop-off** — first launch → first list → first item → first 5 items;
  (1) **add-item friction** — time-to-first-item, add-bar opened-but-abandoned, adds per
  session, keyboard-submit vs tap ratio; (7) **retention proxy** — day-1/3/7 return,
  sessions/week, list still used after N days. Defer rage signals + feature-discovery;
  keep the existing Alexa connect funnel as-is.
- **Error telemetry — the real gap**: the server's `ITelemetryEventSink` still targets
  **Application Insights** (Azure). Post spec-013 AWS migration, if
  `ApplicationInsights:ConnectionString` is unset on the Lambda, `NoOpTelemetryEventSink`
  is active and **every server error + every client-forwarded error event is silently
  dropped** (there's a startup warning that says exactly this).
  - Fix = **CloudWatch structured-log sink (a) + DynamoDB error table (b)** — owner
    decision.
  - `CloudWatchEventSink`: structured JSON log lines (Lambda already streams to
    CloudWatch); query via Logs Insights.
  - DynamoDB error table: raw error events **and** deduped signature rows (signature =
    hash of exception type + normalised top ~5 frames), each row carrying occurrence
    count, first/last seen, and the `githubIssueNumber` once 019 files one. TTL on rows.
  - The client outbox → `POST /events` path already exists and is wired
    (`main.dart` `registerGlobalHandlers()` + `startAutomaticFlushing()`); it just needs
    a sink that actually persists. Device errors therefore land in **both** CloudWatch
    (via the server) and the DynamoDB table.
  - **018-minimal** (pre-invite) = this sink fix + the four priority events. Everything
    else is 018-rest.
- **Alerting is out of scope for 018** — the watcher agent in 019 is the alerting
  mechanism (spec 004 also put alerting out of scope).

### 019 — Autonomous bug-ops (items 9 watcher, 10, 11)

- **System of record: GitHub Issues** (option (a)). Retire the Notion "Work items"
  board. Rewrite the existing `bug-fixer` skill to read GitHub Issues. Migrate the few
  open Notion cards manually. Labels drive the state machine: `auto-filed`,
  `needs-triage`, `needs-info`, `needs-repro`, `ready-to-fix`, `in-progress`,
  `sev:high|med|low`, `stale-resolved`.
- **Three separate scheduled routines** (option (b)), each on its own cadence, all via
  **Claude Code scheduled routines** (`/schedule` — the only genuinely unattended option;
  Claude Desktop has no scheduling):
  1. **Watch**: reads the DynamoDB error table, diffs against issues already filed,
     opens new GitHub issues.
     - **Server errors**: file on **first** occurrence.
     - **Device errors**: file only after **≥ 3 occurrences** (freak one-offs — storage
       full, OEM glitches — shouldn't create issues).
     - **Dedup**: match on error type + crash location; a known signature just adds a
       comment ("happened N more times") to the existing issue, never a new one. Write
       `githubIssueNumber` back onto the signature row.
     - Needs a **GitHub credential in Secrets Manager** if any part runs in a Lambda;
       if fully agent-driven, the routine's own `gh` auth.
  2. **Triage**: `needs-triage` → `ready-to-fix` or `needs-info`/`needs-repro`.
     - Auto-filed error issues: `ready-to-fix` if the cause is clear from stack + code,
       else `needs-repro`. Nothing to ask a human.
     - Human/tester-reported issues: run the sufficiency checklist (trigger /
       current-vs-expected / concrete values / affected screen). If incomplete, post a
       comment listing exactly what's missing + `needs-info`.
     - **Only the owner ever answers `needs-info`** (option (b)) — testers never touch
       GitHub; they email (014 P1-6) and the owner triages into issues. `needs-info`
       comments are a checklist for the owner.
     - Sets `sev:high` (crash / affects sync / data loss), `sev:med`, `sev:low`.
     - Auto-close: a signature not seen for **14 days** with its issue still open →
       comment + `stale-resolved` label (does not close outright).
  3. **Fix**: `ready-to-fix` → branch → minimal fix + test → `flutter test` **and**
     `dotnet test` locally → PR (never opens a junk PR if tests fail; comments instead).
     - **Minimal-change mandate**: smallest change that fixes the bug + its test. No
       opportunistic refactoring or unrelated edits. If an unrelated change is genuinely
       unavoidable, that alone disqualifies auto-merge.
     - **Always opens a PR and stops for review** by default.
     - **Auto-merge gate** (all must hold; otherwise PR-and-stop):
       - Touches **1 production-code file, ≤ 10 lines** changed. **Test-file changes do
         not count** toward this budget and are expected.
       - No change to: `pubspec.yaml`/`*.gradle`, `main.dart`/`app_services.dart`,
         anything under `lib/services/`, `android/`, `infra/`, `*.tf`, CI workflows, the
         categorisation pipeline, the Alexa path, or sync.
       - A new/changed test accompanies the fix and covers the bug.
       - `flutter test` + `dotnet test` green locally; CI (now incl. Flutter) green on
         the PR.
       - Issue was `auto-filed` + `ready-to-fix` with a confirmed repro — **never** a
         human-reported bug.
       - ≤ **1 auto-merge per 24h**; never while a release tag is in flight.
     - **Auto-merge starts DISABLED** (`ALLOW_AUTOMERGE=false`) for the first ~2–4 weeks
       of the tester cohort. The gate is built but dormant; flip it on once the fix
       agent has proven itself.
- **Prerequisite for 019**: wire **Flutter into CI** (`pr-check.yml`) — closes the known
  gap and gives every agent PR a real check. Done as part of this spec.
