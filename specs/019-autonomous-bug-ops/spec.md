# Feature Specification: Autonomous Bug-Ops Pipeline

**Feature Branch**: `019-autonomous-bug-ops`

**Created**: 2026-09-10

**Status**: Draft

**Input**: User description (grilling 2026-09-10, workstream E): "(9, watcher half) A
scheduled agent watches the error store and raises GitHub issues. (10) A scheduled agent
reviews GitHub issues, decides whether there is enough information to fix them, asks for
more detail (from the owner only) or marks them ready-to-fix. (11) A scheduled agent picks
up ready-to-fix bugs and codes the minimal fix, running the full test suites, opening a
PR. GitHub Issues become the single system of record; the Notion 'Work items' board is
retired and the `bug-fixer` skill is rewritten. Auto-merge is gated hard and starts
disabled."

Full decision rationale: [../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md)
§"019".

## Clarifications

### Session 2026-09-10

- Q: GitHub Issues or Notion? → A: GitHub Issues, single system of record. Retire the
  Notion board, rewrite `bug-fixer`, migrate open cards manually.
- Q: How many routines? → A: Three separate scheduled routines (watch / triage / fix),
  each on its own cadence, via Claude Code scheduled routines (`/schedule`).
- Q: When does the watcher file an issue? → A: Server errors on first occurrence; device
  errors only after ≥ 3 occurrences. Dedupe by error type + crash location; a known
  signature gets a comment, never a new issue.
- Q: Who answers `needs-info`? → A: Only the owner. Testers never touch GitHub.
- Q: Does the fix agent merge? → A: Opens a PR and stops by default. A hard auto-merge
  gate exists but **starts disabled** for the first 2–4 weeks.
- Q: "Trivial" line budget? → A: 1 production-code file, ≤ 10 lines. Test-file changes do
  not count and are expected. Minimal-change mandate: no opportunistic refactoring.
- Q: Can the fix agent trust its own work? → A: It must run `flutter test` + `dotnet
  test` before opening a PR. Flutter is wired into CI as part of this spec.

## User Scenarios & Testing *(mandatory)*

### User Story 1 — New errors become triaged GitHub issues automatically (Priority: P1)

An error appearing in production becomes a GitHub issue with a useful triage, without a
human watching logs.

**Independent Test**: Seed the DynamoDB error table with a new server-error signature; run
the watch routine → a GitHub issue is created with `auto-filed` + `needs-triage`, stack
trace, and counts, and `githubIssueNumber` is written back to the signature row. Run the
triage routine → the issue gets `ready-to-fix` or `needs-repro` + a severity label + a
plain-language cause analysis. Seed 20 more occurrences of the same signature; re-run
watch → no new issue, a "happened 20 more times" comment instead.

**Acceptance Scenarios**:

1. **Given** a new **server**-error signature with no `githubIssueNumber`, **When** the
   watch routine runs, **Then** it opens one GitHub issue (`auto-filed`, `needs-triage`,
   `sev:` unset) containing exception type, normalised stack, first/last seen, occurrence
   and distinct-device counts — and records the issue number on the signature row.
2. **Given** a new **device**-error signature with fewer than 3 occurrences, **When** the
   watch routine runs, **Then** it does **not** open an issue.
3. **Given** a device-error signature reaching 3 occurrences (or 2 distinct devices),
   **When** the watch routine runs, **Then** it opens an issue as in scenario 1.
4. **Given** a signature that already has a `githubIssueNumber`, **When** new occurrences
   accumulate, **Then** the routine adds a single summarising comment (not one per
   occurrence) and never opens a second issue.
5. **Given** a `needs-triage` issue, **When** the triage routine runs, **Then** it sets
   `ready-to-fix` (cause clear from stack + code) or `needs-repro` (real but unclear),
   adds `sev:high|med|low`, and posts a cause analysis naming suspected files.
6. **Given** a signature not seen for 14 days with an open issue, **When** the triage
   routine runs, **Then** it comments and applies `stale-resolved` (does not close).

---

### User Story 2 — Human-reported bugs get a sufficiency check (Priority: P2)

A bug the owner files (often from a tester's feedback email) is checked for enough detail
to act on.

**Acceptance Scenarios**:

1. **Given** an issue without the `auto-filed` label, **When** the triage routine runs,
   **Then** it applies the sufficiency checklist (trigger / current-vs-expected / concrete
   values / affected screen).
2. **Given** the issue is missing any checklist item, **When** triaged, **Then** the
   routine posts a comment listing exactly what is missing and applies `needs-info` —
   addressed to the owner (never @-ing a tester).
3. **Given** a `needs-info` issue the owner then completes, **When** re-triaged, **Then**
   it moves to `ready-to-fix` or `needs-repro`.
4. **Given** a human-reported issue, **When** it reaches `ready-to-fix`, **Then** it is
   still **never** eligible for auto-merge (human-reported → always human-reviewed PR).

---

### User Story 3 — Ready bugs get a minimal fix PR (Priority: P2)

A `ready-to-fix` issue produces a small, tested pull request.

**Independent Test**: Label a known small bug `ready-to-fix`; run the fix routine → a
branch + PR appears, linked to the issue, with the minimal code change plus a test that
fails without the fix, `flutter test` and `dotnet test` both green in the run log, and the
issue labelled `in-progress`. With auto-merge disabled, the PR waits for review.

**Acceptance Scenarios**:

1. **Given** a `ready-to-fix` issue, **When** the fix routine runs, **Then** it creates
   `bugfix/<slug>` off `main`, makes the **smallest** change that fixes the bug, adds or
   updates a test that covers it, and opens a PR that links and will auto-close the issue.
2. **Given** the fix, **When** the routine runs the suites, **Then** it runs `flutter
   test` AND `dotnet test`; if either fails, it does **not** open a PR — it comments on
   the issue with the failure and leaves the label unchanged.
3. **Given** a PR is opened, **When** CI runs, **Then** CI now includes `flutter test`
   (wired in this spec) and must pass.
4. **Given** the fix would require touching more than 1 production file, > 10 production
   lines, or any excluded path (deps/build, wiring, `lib/services/`, `android/`, `infra/`,
   `*.tf`, CI, categorisation, Alexa, sync), or any opportunistic/unrelated change,
   **When** the routine evaluates auto-merge, **Then** the PR is marked for human review
   regardless of the auto-merge flag.
5. **Given** `ALLOW_AUTOMERGE=false` (the default), **When** any PR is opened, **Then** it
   waits for human review — the routine never merges.
6. **Given** `ALLOW_AUTOMERGE=true` and a PR meeting every gate condition, **When** CI is
   green, **Then** the routine may merge it, at most once per 24h and never while a
   release tag workflow is in flight.

---

### Edge Cases

- Watch routine run fails / is skipped → no data lost (the DynamoDB error table is the
  durable record); next run catches up.
- Two routines run concurrently → issue/label operations are idempotent; a signature row
  write uses a conditional update so a double-file cannot happen.
- The fix routine can't reproduce a `ready-to-fix` bug in tests → comments, moves to
  `needs-repro`, does not open a PR.
- A `bugfix/<slug>` branch already exists → the routine appends a short hash rather than
  colliding.
- GitHub API/credential failure → the routine stops and reports; it never leaves a
  half-created issue without recording state.
- An auto-filed issue whose signature stops occurring before triage → triage still runs
  once, likely `stale-resolved`.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: GitHub Issues MUST be the single bug system of record. The Notion "Work
  items" board is retired; open cards are migrated manually; the `bug-fixer` skill is
  rewritten to operate on GitHub Issues.
- **FR-002**: A label taxonomy MUST drive state: `auto-filed`, `needs-triage`,
  `needs-info`, `needs-repro`, `ready-to-fix`, `in-progress`, `sev:high|med|low`,
  `stale-resolved`.
- **FR-003**: Three separate Claude Code scheduled routines MUST exist — **watch**,
  **triage**, **fix** — each independently scheduled and independently runnable.
- **FR-004**: The watch routine MUST read the DynamoDB error signature rows, open one
  GitHub issue per new qualifying signature, write `githubIssueNumber` back, and comment
  (not re-file) for signatures that already have an issue.
- **FR-005**: Qualification: **server** errors qualify on the first occurrence; **device**
  errors qualify at ≥ 3 occurrences or ≥ 2 distinct devices.
- **FR-006**: The triage routine MUST label auto-filed issues `ready-to-fix` or
  `needs-repro` with a severity and a cause analysis; MUST run the sufficiency checklist
  on human-reported issues and apply `needs-info` (owner-addressed) when incomplete; and
  MUST apply `stale-resolved` to issues whose signature has been quiet for 14 days.
- **FR-007**: The fix routine MUST, for each `ready-to-fix` issue: branch from `main`,
  make the minimal change plus a covering test, run `flutter test` AND `dotnet test`, and
  open a linked PR only if both pass — otherwise comment and leave the label.
- **FR-008**: The fix routine MUST make no change beyond what fixes the bug and its test —
  no refactoring, formatting sweeps, or unrelated edits.
- **FR-009**: Flutter MUST be wired into CI (`.github/workflows/pr-check.yml`) so every PR
  (agent or human) runs `flutter test`.
- **FR-010**: Auto-merge MUST be governed by a flag defaulting to **off**. When on, a PR
  is auto-merge-eligible only if ALL hold: ≤ 1 production-code file and ≤ 10 production
  lines changed (test files exempt); no excluded-path change; a covering test present;
  local suites + CI green; the issue is `auto-filed` + `ready-to-fix` with a confirmed
  repro (never human-reported); ≤ 1 auto-merge per 24h; no release workflow in flight.
- **FR-011**: Any credential needed (GitHub token / App for issue + PR operations) MUST be
  stored in AWS Secrets Manager (if a Lambda participates) or supplied to the routine's
  environment, scoped to issues + pull-requests on the one repo.
- **FR-012**: No routine may modify `main` directly; all changes land via PR.

### Key Entities

- Consumes **ErrorSignature** rows from spec 018 (adds `githubIssueNumber` usage).
- **GitHub Issue** — labels + comments as the state machine; no separate datastore.
- Routine definitions live in `.claude/` (skills / scheduled-routine configs) and
  `.github/`.

## Success Criteria *(mandatory)*

- **SC-001**: A seeded new server-error signature becomes a triaged GitHub issue
  (labels + cause analysis) across one watch + one triage run, with the issue number on
  the signature row.
- **SC-002**: 20 further occurrences of that signature produce zero new issues and one
  summarising comment.
- **SC-003**: A device-error signature does not produce an issue until its 3rd occurrence.
- **SC-004**: An incomplete human-reported issue gets a `needs-info` comment listing the
  missing checklist items, addressed to the owner.
- **SC-005**: A `ready-to-fix` small bug produces a linked PR with a failing-without-fix
  test and green `flutter test` + `dotnet test`; with the default flag, it is not merged.
- **SC-006**: `pr-check.yml` runs `flutter test` on PRs.
- **SC-007**: The `bug-fixer` skill operates on GitHub Issues; the Notion board is no
  longer referenced anywhere in `.claude/`.

## Out of Scope

- Auto-merge being enabled at ship time (built, dormant).
- Server-side (.NET) auto-fixes beyond what the same gate allows — same routine, same
  rules; no special-casing.
- Any change to how errors are captured or stored (that is spec 018).
- Alerting channels beyond GitHub issues (no Slack/email/push in this spec).
- Auto-closing issues (the routine only labels `stale-resolved`; humans close).
- Triaging or fixing feature requests / design feedback — bugs only.

## Dependencies & Assumptions

- **Depends on spec 018-minimal** — the DynamoDB error table + signature rows are the
  watch routine's input.
- Claude Code scheduled routines (`/schedule`) are available to the owner's account.
- The existing `bug-fixer` skill (`.claude/skills/bug-fixer/`) is the starting point for
  the fix routine's logic (sufficiency checklist, branch/PR flow) — ported off Notion.
- `gh` CLI / GitHub API access from the routine environment.
- AWS/Terraform (Secrets Manager entry, any DynamoDB read policy) is maintainer-run.

## Execution Notes

Next: `/speckit.plan`. Fifth and final workstream — after 018-minimal and after the
tester invite. Start all three routines at low frequency (watch every 4–6h, triage daily,
fix daily) and tighten once trusted. Keep `ALLOW_AUTOMERGE=false` until the fix routine
has a track record.
