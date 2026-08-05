---
description: Create a git worktree for a new feature, switch into it, and kick off the spec-kit specify workflow
---

# New Feature

## User Input

```text
$ARGUMENTS
```

## Purpose

Use this command only when starting a brand-new feature that Claude will build end-to-end. It creates an isolated git worktree for the feature, switches the session into it, and kicks off the spec-driven workflow (`speckit.specify`) so a spec is drafted before any implementation begins.

## Execution

1. **Parse arguments**: The first whitespace-separated token in `$ARGUMENTS` is the worktree name. Everything after it is the feature description.
   - If `$ARGUMENTS` is empty, or there is no text after the first token (no description), stop and ask the user for whichever piece is missing — do not guess a feature description.
   - Normalize the worktree name: lowercase it, replace spaces/underscores with hyphens, and strip any character that isn't a letter, digit, `.`, `_`, or `-`. Keep it under 64 characters.

2. **Refuse if already inside a worktree**: This command is for starting new work from the main repo only. If the session is already inside a worktree (a prior `EnterWorktree` call this session, or the working directory is under a `*.worktrees/` path), stop and tell the user to finish or exit the current worktree first — do not create a nested worktree.

3. **Bump the app version on `main` before branching**: Every worktree must start from its own reserved version so two features never build/tag with the same version. This step commits directly to `main`, so its preconditions are strict:
   - Run `git rev-parse --abbrev-ref HEAD`. If it is not `main`, stop and ask the user to `git checkout main` first — do not switch branches for them.
   - Run `git status --porcelain`. If it reports anything, stop and ask the user to commit or stash their changes on `main` first — do not stash automatically and do not proceed with a dirty tree.
   - Read `src/FoodManager.Flutter/pubspec.yaml` and find the `version:` line (format `major.minor.patch`, e.g. `0.1.001`). Increment the last dot-separated component by 1, preserving its zero-padded width when the result still fits that width (e.g. `0.1.001` → `0.1.002`; `0.1.999` → `0.1.1000`, width grows rather than truncating).
   - Edit that line in place, then run `git add src/FoodManager.Flutter/pubspec.yaml` and commit with a message like `Bump app version to 0.1.002 for new feature worktree` (include the standard `Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>` trailer used elsewhere in this repo). Do not push — this stays a local commit; the user pushes `main` on their own schedule.
   - Note the new version string; it will be reported to the user in step 7.

4. **Create and enter the worktree**: `EnterWorktree`'s `name` parameter has no location override — it always creates worktrees under `.claude/worktrees/` inside the repo. Worktrees for this project must live in the sibling `C:\repos\food-manager.worktrees` directory instead, so create it manually and then enter it by path:
   - Set `CURRENT_BRANCH` to `worktree-<name>` (the normalized name from step 1).
   - Run `git worktree add -b "$CURRENT_BRANCH" "../food-manager.worktrees/<name>" HEAD` from the main repo root. This branches from the version-bump commit just made in step 3.
     - If this fails because the branch or directory already exists, report it to the user and ask them to pick a different name — do not silently choose one yourself.
   - Call `EnterWorktree` with `path` set to `C:\repos\food-manager.worktrees\<name>` (the directory just created) to switch the session into it. Do not pass `name` here — that would create a second, unwanted worktree inside `.claude/worktrees/`.

5. **Open the worktree in a new VS Code window**: Run `code -n "C:\repos\food-manager.worktrees\<name>"` (the `-n`/`--new-window` flag is required — without it VS Code reuses an existing window instead of opening this worktree in its own). If the `code` command isn't found, tell the user VS Code's CLI isn't on PATH and skip this step rather than failing the whole command.

6. **Kick off the spec**: This repo's `before_specify` hook (`speckit.git.feature`) is mandatory and would otherwise try to create a *second*, different branch on top of the one `EnterWorktree` just made. Avoid that collision: invoke the `speckit.specify` skill with `GIT_BRANCH_NAME` explicitly set to `CURRENT_BRANCH` (per the `GIT_BRANCH_NAME` override documented in `speckit.git.feature`), and pass the feature description (the text after the worktree name) as the skill's input. This creates `specs/00N-feature-name/spec.md` per this repo's spec-driven workflow, without touching the branch again.

7. **Stop once the spec is drafted.** Do not proceed to `/speckit.plan`, `/speckit.tasks`, or implementation. Report the spec file location, the reserved app version from step 3, and any `[NEEDS CLARIFICATION]` markers the spec raised, then wait for the user to review and give the next instruction.

## Notes

- Worktrees created by this command live in `C:\repos\food-manager.worktrees\<name>` (branch `worktree-<name>`), not `.claude/worktrees/` — that's `EnterWorktree`'s in-repo default, which this command deliberately bypasses via `git worktree add` + `EnterWorktree --path`.
- The session stays inside the new worktree after this command finishes, so follow-up work (plan, tasks, implementation) continues there rather than in the main checkout.
- Because the worktree was entered via `path` rather than created via `name`, `ExitWorktree` will not delete it — `action: "keep"` is the only option, per its own documented scope. To remove a finished/abandoned worktree, run `git worktree remove C:\repos\food-manager.worktrees\<name>` (and delete the `worktree-<name>` branch) from the main repo.
- **Never hand-edit `src/FoodManager.Flutter/pubspec.yaml`'s `version:` field from inside a feature worktree.** Step 3 is the only place that should touch it. As long as that holds, merging a feature branch back into `main` is conflict-free even if `main` has been bumped further by other `new-feature` calls in the meantime: the feature branch's side of the version line is identical to the merge-base, so a 3-way merge (or squash-merge) always takes `main`'s current value with no conflict.
