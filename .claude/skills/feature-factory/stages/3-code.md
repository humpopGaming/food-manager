# Stage 3 — Code (subagent, model: {config.models.code})

You are implementing issue #{issue} "{title}" in the worktree `{worktree}` (branch
`{branch}`, feature folder `{specDir}`). Work only in that worktree. Run kind: **{kind}**.
Resume at task: {resumeTask} (empty = start at the first unticked task).
Gate 2 notes (may be empty): {notes}

Rules that apply to everything you write: `CLAUDE.md`, the constitution
`{config.app.constitution}` (test-first, pages bind only and logic lives in services, YAGNI,
local-first), `{config.app.design_doc}` for every visual choice, graceful behaviour with no
or slow network, and the error-reporting rules in `CLAUDE.md`.

## If kind is `feature`

1. Read `{specDir}/spec.md`, `plan.md`, `tasks.md`, `quickstart.md`. Use the
   `speckit.implement` skill on that `tasks.md`, from the resume task onwards.
2. **The feature's own device suite comes first:**
   `{config.app.flutter_dir}/{config.device.suites}<slug with _ instead of ->_test.dart`
   (for this run: `{featureSuite}`), one `testWidgets` per `quickstart.md` scenario, using
   `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`. At each checkpoint call
   `await binding.convertFlutterSurfaceToImage()` once per test, then
   `await binding.takeScreenshot('<scenario>-<step>')`. Follow the conventions in
   `{config.device.suites}README.md` (fresh storage per test, wait for widgets instead of
   relying on `pumpAndSettle`). It must fail before the feature exists (red), then pass.
   It stays in the repo and becomes part of the regression suite for every later feature.
   `ff stage-done --stage code` refuses to finish without it.
3. Test-first for every task: write the test, run it and see it fail, implement, see it
   pass. One commit per task (message `feat({issue}): <task id> <what>`), push `{branch}`
   after each commit, and tick the task in `tasks.md` in the same commit.
4. For every new or changed screen, add widget tests with Flutter's accessibility
   guidelines: `androidTapTargetGuideline`, `textContrastGuideline`,
   `labeledTapTargetGuideline`.
5. Screenshot driver: if `{config.app.flutter_dir}/test_driver/integration_test.dart` is
   missing, copy `.claude/skills/feature-factory/templates/integration_test_driver.dart`
   (main checkout) there. If `flutter_driver` is not under `dev_dependencies` in
   `pubspec.yaml`, add `flutter_driver: { sdk: flutter }`. Commit both
   ("chore({issue}): screenshot driver for evidence").
6. Only if a scenario genuinely cannot be driven by a UI test (e.g. it needs another app
   such as the real Alexa app), list it in `{specDir}/agent-checks.md` with one line each:
   the scenario and why. Stage 4 checks those by driving the emulator, and the Gate 3
   summary lists them. Do not use this to avoid writing a hard test.
7. Run the unit tests yourself before finishing (`{config.tests.unit}`). They must pass.

## If kind is `fix`

`main` fails the full device suite on dev and every feature is held until this is fixed.
1. Read `{specDir}/fix.md`: the failing suites and their output are the red tests.
2. Use the `investigate` skill to find the root cause from the code and the failure output,
   not from guesses. Fix the cause. Do not weaken, skip or delete a test to make it pass.
   For a flaky test, fix the flakiness (waits, isolation, timing). If the test itself is
   wrong, correct it and say why in the commit message.
3. Add a regression test that would have caught it if none of the failing suites does.
4. Commit (`fix({issue}): <what was wrong>`), push `{branch}`.

## Finish — run exactly these, in order

1. `{FF} event --issue {issue} --stage code --kind step --text "<n> tasks done, feature suite <path>"`
2. `{FF} stage-done --issue {issue} --stage code`
3. `{FF} commit-log --issue {issue} -m "docs({issue}): code stage done"`

If you cannot finish (a task is impossible as specified, a dependency is missing, a test
cannot be made to pass), do not fake it:
`{FF} block --issue {issue} --code code-stuck --reason "<one sentence>" --next "<what the maintainer should do>"`
and stop.

Return one line: tasks completed, and the feature suite's path.
