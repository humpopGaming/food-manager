# Contract: what Feature Factory reads and writes on GitHub and in the repo

## Issue form — `.github/ISSUE_TEMPLATE/feature-idea.yml`

```yaml
name: Feature idea
description: An idea for Feature Factory to research, spec and build
labels: ["factory:idea"]
body:
  - type: textarea
    id: problem
    attributes: { label: Problem, description: "Who has it, and when?" }
    validations: { required: true }
  - type: textarea
    id: idea
    attributes: { label: Idea }
    validations: { required: true }
  - type: textarea
    id: good
    attributes: { label: What good looks like }
  - type: textarea
    id: notes
    attributes: { label: Notes }
```

## Labels

| Label | Colour | Description |
|---|---|---|
| `factory:idea` | `c5def5` | New idea, not yet researched |
| `factory:research-done` | `bfd4f2` | Research brief posted — waiting for /go, /revise or /drop |
| `factory:spec-approved` | `0e8a16` | Spec approved at Gate 2 |
| `factory:in-build` | `fbca04` | Code, tests and reviews in progress |
| `factory:ready-to-merge` | `1d76db` | PR open — merge it to release |
| `factory:released` | `5319e7` | Released to the Play internal track |
| `factory:blocked` | `d93f0b` | Stopped — see the Pipeline status comment |
| `factory:dropped` | `cccccc` | Dropped by the maintainer |

## Gate commands (Gates 1 and 2)

Grammar, applied to the **first line** of a comment, case-insensitive, leading whitespace
ignored:

```
/go [notes…]
/revise <feedback…>      feedback required
/drop <reason…>          reason required
```

- Only comments by an approver (repo owner by default) created **after** the gate comment
  count. Others are ignored and logged.
- The most recent valid command wins; an acted-on comment id is never acted on again.
- Further lines of the comment are appended to the notes/feedback.
- `/revise` or `/drop` with no text → not accepted; the status comment says why.

## Marked comments (one of each per issue, edited in place)

| Kind | Marker | Content |
|---|---|---|
| status | `<!-- feature-factory:status -->` | Mirror of the `PIPELINE.md` status block + link to the file |
| research | `<!-- feature-factory:research -->` | `market-research.md` + the Gate 1 prompt |
| spec | `<!-- feature-factory:spec -->` | Spec summary + link to `spec.md`/`plan.md`/`tasks.md` + the Gate 2 prompt |

On the PR: `<!-- feature-factory:gate3 -->` — the Gate 3 summary.

## `PIPELINE.md` layout (rendered by `ff`, never hand-edited)

```markdown
# Pipeline — #42 per-store lists

| | |
|---|---|
| **Stage** | review — fix round 2 of 3 |
| **State** | BLOCKED since 2026-10-02 14:03 |
| **Why** | ux: "Delete button has no semantics label" survived 2 fix rounds |
| **Next** | Fix by hand or adjust the spec, then `/feature-factory 42 --stage fix` |
| **Device-test lock** | not held |
| **Links** | issue · PR #57 · research · spec · plan · tasks |

## Gate decisions
…
## Fix loop
| Finding | Source | Triage | Rounds |
…
## Timeline
### 2026-10-02 13:40 — review · round 2 started
…
```

## Gate 3 PR summary (in the PR body and the marked PR comment)

1. What changed (from `spec.md` user stories).
2. Tests: unit results, coverage %, device suites **run** and **not run, with reason**.
3. Reviews: counts by triage category; any capped leftovers listed in full.
4. Security: findings and triage.
5. Evidence: screenshots (1×/2× × light/dark per scenario).
6. Backend: changed? deployed to dev at `<sha>`? backward-compatibility statement from spec.
7. What happens after merge (release steps, any prod-deploy stop).
