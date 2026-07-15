---
name: bug-fixer
description: Scans the Food Manager "Work items" Notion board for bug tickets, fixes the ones with enough detail, and marks the rest as blocked with an explanatory comment. Use when the user says "run bug fixer", "fix the bugs on the board", "process the work items board", or similar.
---

# Bug Fixer

Processes every item on the fixed Notion board:
`https://app.notion.com/p/Work-items-39d4b3ac7f0180e0b33bd6ead44a694d`

## 0. Preconditions

**Notion auth.** Try fetching the board. If the Notion MCP tools are unavailable or
return an auth error, stop immediately and tell the user in plain terms:
"Notion isn't connected — run `/mcp` and authenticate 'claude.ai Notion' before
running bug-fixer." Do not attempt to re-authenticate yourself.

**Write permissions.** Write ability (status updates, comments, schema edit) can only
be confirmed by attempting a write and checking the result — don't assume upfront.
The first time a write fails for permissions, stop processing that item, tell the
user exactly which action failed (e.g. "couldn't update Status on '<title>' — no
write permission on this Notion database"), and continue with other items only if
the failure looks item-specific rather than connection-wide. If a git push fails
(no push access to remote), tell the user clearly and leave the fix on the local
branch rather than failing silently.

## 1. Gather items

1. Fetch the board page, then its inline database, to get the data source and the
   Board view URL.
2. Query the view for items whose Status is **"Not started"** and whose title
   starts with the word "Bug" (case-insensitive). Skip everything else.
3. For each remaining item, fetch the page (with `include_discussions: true`) and
   pull its comments via `notion-get-comments` (page_id must be a bare UUID, not a
   URL — strip `https://app.notion.com/p/` and dashes-format as
   `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`).

## 2. Sufficiency checklist

A ticket is **sufficient** only if the title + comment(s) together answer all of:

1. **Trigger** — what action/condition reproduces the bug?
2. **Current vs expected behavior** — what happens now vs. what should happen?
3. **Concrete values** — if the fix involves visual/stateful behavior (colors,
   timings, sizes, animation, state transitions), are specific values given? A
   description like "should look better" is not sufficient; hex codes, durations,
   named states are.
4. **Affected scope** — which screen/component/page does this apply to?

Any one missing → **insufficient**. Note which specific item(s) are missing; this
becomes the blocked comment.

## 3. Sufficient items — auto-implement, smoke test, then PR

For each sufficient item:

1. Set Notion Status to "In progress" for that item.
2. Create a branch off `main`: `bugfix/<slug>`, where slug is the ticket title
   lowercased, non-alphanumeric runs collapsed to single hyphens, trimmed. If a
   branch with that name already exists locally or on the remote, ask the user
   how to proceed (reuse it / suffix it) rather than overwriting.
3. Investigate the relevant code and implement the fix directly on that branch —
   no pause for approval when the ticket is sufficient. Commit the change.
4. **Smoke test** the fix against the ticket's acceptance criteria (the
   trigger/expected-behavior details captured in step 2 of the sufficiency check):
   exercise the affected flow (build/run/test as appropriate for the change) and
   confirm the previously-broken behavior now matches "expected."
   - If the smoke test **passes**: push the branch and raise a pull request
     referencing the Notion item. Leave Status as "In progress" if the PR is not
     yet merged (do not mark "Done" — that's the user's/reviewer's call).
   - If the smoke test **fails**: do not open a PR. Leave the fix committed on the
     local branch, set Status back to "Blocked" (see step 4.1 for adding the
     option if needed), and comment on the page explaining what failed and that
     the branch has a WIP attempt for reference.
5. If a git push fails (no push access to remote), tell the user clearly and leave
   the fix on the local branch rather than failing silently.

Process items sequentially — finish one item's implementation/smoke-test/PR (or
blocked outcome) before moving to the next.

## 4. Insufficient items — stop and report, leave "Not started"

1. Do **not** change the item's Status — it stays in "Not started" since work
   never began.
2. Add a comment on the page via `notion-create-comment` explaining specifically
   which checklist item(s) are missing and what info is needed, e.g.:
   "bug-fixer: missing concrete values — comment describes the bug but doesn't
   specify the expected colors/timing. Needs a spec before this can be
   implemented."
3. Report this back to the user directly (don't just leave it in Notion) — name
   the item and the specific missing detail(s) — and stop processing that item.

## 5. Summary

After processing all items, report a short list: which were fixed (with branch and
PR link), which failed their smoke test (with branch left in place), which were
left in "Not started" for missing detail (with reason), and any that failed due to
permissions or errors — so the user sees the full picture without digging through
Notion.
