# 021 Feature Factory — status

## 2026-10-03

**Built — every stage, revised design (spec/plan/research "Revision 2026-10-02"):**
- `ff` helper: 318 tests, `dart analyze --fatal-infos` clean. New since 2026-09-27: config for
  `local_api` / Deploy to Dev / Promote to Prod (old keys refused with what replaced them),
  the `factory:main-regression` label, the local API runner, emulator helper, full
  regression runner, evidence runner, change detection, fix-loop rules, main health and
  dev-run results, dev-run lookup and the Promote to Prod handoff check, `status`, `unlock`,
  `cleanup`, `begin --fix`, and stage-done guards (feature suite, full pass at HEAD,
  handoff ready).
- Stage prompts 2–7, the spec-gate and Gate 3 templates, the screenshot driver template,
  and `SKILL.md` with the held action and the fix-run switch.
- Food Manager's `.claude/feature-factory.yml` uses the new keys and validates.
- `CLAUDE.md`, `RELEASE-CHECKLIST.md` §1 and the Tests workflow (new `ff` job) updated.
- Branch merged with `main` (release pipeline, SignalR removal) on 2026-10-03.

**Checked against the real repo (read-only):** `ff doctor` (config valid), `ff status`,
`ff main-health`.

**Not done — needs the maintainer (nothing below has been run):**
1. Machine: put `%LOCALAPPDATA%\Android\Sdk\platform-tools` and `...\emulator` on PATH;
   `winget install gitleaks`. `doctor` reports exactly these today.
2. T035: approve the GitHub writes — create the 9 `factory:*` labels and merge the config +
   issue form to `main` (the setup stage opens that PR).
3. T036, T041, T045, T057: run the quickstart scenarios on a test issue (research → Gate 1 →
   drop; status/unlock; spec through Gate 2; an interrupted stage 3).
4. T061–T063: the two pilots (an app-only idea, then a backend-touching one) and the
   SC-003 review of their `PIPELINE.md`s. Quickstart §8 (main-regression hold) during or
   after them.
5. First real device run will confirm two things only an emulator can: that
   `dotnet run --project src/FoodManager.Api -- --environment Development` comes up on
   `https://localhost:5001/health` from a feature worktree, and that the screenshot driver
   writes evidence once `flutter_driver` is added (the code stage adds it).
