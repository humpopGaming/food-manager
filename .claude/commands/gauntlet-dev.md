---
description: Runs the full grilling -> spec-kit -> design -> implement -> test-gate -> emulator-verify -> review-loop -> PR -> Play-listing pipeline for a new feature, end-to-end, with four defined checkpoints for explicit user approval.
---

# Gauntlet Dev

## User Input

```text
$ARGUMENTS
```

## Purpose

A single entry point for this repo's full feature pipeline, replacing the manual grilling -> speckit -> implement -> review -> PR sequence the user otherwise repeats by hand every time. It chains existing skills/commands rather than reimplementing them, uses a smarter model (Opus 5) for technical design and a cheaper model (Sonnet 5) for implementation, and runs the three review passes as a gauntlet-style loop (parallel harsh critics, fix, repeat, no fixed round cap) until clean. It pauses at four checkpoints for your explicit go-ahead; it never infers approval from silence.

If `$ARGUMENTS` is empty, ask the user for the raw feature idea before doing anything else.

## Execution

### Phase 0 — Grilling

1. Invoke the `grilling` skill with `$ARGUMENTS` as the idea to interview about. Let it run its normal one-question-at-a-time interview to convergence.
2. Once grilling has reached shared understanding, synthesize a **distilled brief**: one tight paragraph summarizing the decisions actually settled (not a transcript dump), plus a proposed kebab-case worktree name (<64 chars). Show both to the user for a final glance/edit before continuing — do not skip this even though grilling itself was interactive, since the brief is a lossy compression of that conversation.

### Phase 1 — Worktree + Spec (Checkpoint 1)

3. Invoke the `new-feature` command with the worktree name as its first token and the distilled brief as the description, exactly as `new-feature.md` expects (`<worktree-name> <description>`).
4. `new-feature` stops itself after drafting `spec.md`. **Checkpoint 1**: relay its report (spec path, reserved app version, any `[NEEDS CLARIFICATION]` markers) to the user and STOP. Wait for explicit approval before continuing — do not proceed on an unrelated follow-up message.

### Phase 2 — Spec-kit gates (Checkpoint 2)

5. Run `speckit.clarify` inline in this session (it's interactive by nature — up to 5 targeted questions, answered by the user directly).
6. Launch a foreground Agent (`subagent_type: claude`, `model: opus`) with a self-contained prompt: read `spec.md` for this feature, then invoke `speckit.plan` followed by `speckit.tasks` via the Skill tool, and report back the resulting `plan.md`/`tasks.md` paths and a short summary of key design decisions made. This is the "smart model designs" stage — do not let Sonnet (the default) generate plan/tasks itself.
7. Run `speckit.analyze` inline (read-only). If it reports any CRITICAL findings, do not proceed past this step — surface them and ask whether to fix the spec/plan/tasks or override.
8. **Checkpoint 2**: present `plan.md`/`tasks.md` (or a summary of the Opus agent's key decisions) plus the analyze report to the user and STOP. Wait for explicit approval before implementation begins.

### Phase 3 — Implementation + test gate

9. Launch a foreground Agent (`subagent_type: claude`, `model: sonnet`) with a self-contained prompt: read `plan.md`/`tasks.md`/`data-model.md`/`quickstart.md` for this feature and invoke `speckit.implement`, following its own TDD/phase/dependency ordering, committing after each task or logical group per `tasks.md`'s own conventions.
10. Test gate: run `flutter test` from `src/FoodManager.Flutter`. If `git diff` against the branch point touches `src/FoodManager.Api` or `src/FoodManager.Shared`, also run `dotnet test FoodManager.slnx`. On failure, hand the failure output back to a fresh Sonnet implementer Agent call to fix, then re-run the gate. If substantially the same test failure recurs two rounds running, STOP and escalate to the user with both rounds' output rather than continuing to loop — this mirrors the review-loop stall rule in Phase 5.

### Phase 4 — Emulator verification

11. Invoke the `run` skill to launch the app on the `FoodManager_API35` emulator and walk through this feature's `quickstart.md` scenarios (toggling airplane mode per scenario where the spec calls for it), capturing screenshots of each. These get attached to the Checkpoint 3 report — this is a real automated pass, not a placeholder for the user to redo, though they're free to repeat it themselves.

### Phase 5 — Review loop (Checkpoint 3)

12. Repeat rounds until clean, no fixed round cap:
    a. Fan out three parallel foreground Agent calls against the current diff: the global `code-review` skill (correctness/simplification), the global `security-review` skill, and the `flutter-dart-code-review` skill scoped explicitly to just §7 Accessibility plus the relevant accessibility-adjacent items in §3 (Theming/contrast, tappable target size) — instruct this third agent to ignore the rest of that skill's checklist, since code-review/security-review already cover those angles.
    b. Merge all findings from the three passes. If the merged list is empty, the loop is done — proceed to step 13.
    c. Compare this round's findings against the previous round's (by file + summary). If substantially the same finding recurs two rounds in a row, STOP and escalate to the user with both rounds' findings and what was tried, rather than continuing to loop on it. Fresh/different findings in the same round do not trigger this — only a stall does.
    d. Otherwise, launch one Sonnet implementer Agent call to fix everything found this round in a single pass, then loop back to (a) with a fresh round (fresh context per reviewer — do not let a reviewer see its own prior "good effort" framing).
13. **Checkpoint 3**: present the clean result (or the escalated stall from 10 or 12c), the test-gate outcome, and the Phase 4 screenshots to the user and STOP. Wait for explicit approval before raising a PR — PRs are a shared-visibility action requiring confirmation regardless.

### Phase 6 — Pull request

14. Follow this session's standard PR-creation convention: review `git status`/`git diff`/`git log` against `main`, draft a title under 70 characters and a Summary/Test plan body, then `gh pr create`. Report the PR URL to the user.

### Phase 7 — Play Store listing check

15. Diff this feature's `spec.md` (Key Entities section, any new data collected/shared, new permissions, new user-facing capability worth describing) against `deploy/store-listing/descriptions.md` and `docs/google-play/data_safety_export.csv`. If something changed that those files don't reflect, propose concrete text/CSV edits in chat — for both the repo files and their Play Console UI equivalents, since the CSV isn't itself the live source of truth. Do not edit these files automatically. If nothing relevant changed, say so in one line and skip the rest of this phase.

### Phase 8 — Worktree cleanup

16. Ask the user whether to remove the worktree now that the PR is up (`git worktree remove` + delete the `worktree-<name>` branch, per `new-feature.md`'s own documented cleanup command). Do not remove it without an explicit yes — the branch may still need follow-up commits for review comments.

## Notes

- Every "Checkpoint" step is a hard stop: wait for explicit user approval before continuing. Do not infer approval from silence, from an unrelated message, or from the absence of objections.
- Phases 2's design stage and Phase 3/5's implementation/fix stages run as separate Agent calls specifically so the model split (Opus for design, Sonnet for implementation and fixes) is enforced — do not perform that work directly in this (Sonnet-default) session instead of delegating.
- The review loop's "no fixed round cap" is deliberate (gauntlet-loop philosophy: exit on winning, or the user stopping the run) — the stall-detection rule in 12c is the only exception, and it escalates rather than silently capping.
- This command assumes it starts from `main` with a clean working tree, per `new-feature.md`'s own preconditions — if those aren't met, stop at Phase 1 and let `new-feature` surface that.
