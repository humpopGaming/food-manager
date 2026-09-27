# 021 Feature Factory — status

## 2026-09-27

**Built (T001–T034, T036a–b):** the `ff` helper (186 tests, `dart analyze` clean), `SKILL.md`,
the setup and research stage prompts, the issue form and research brief templates, and
Food Manager's `.claude/feature-factory.yml`.

**Run against this repo (quickstart §1–§2, local part):**
- `ff setup` drafted the config. Two bugs found and fixed test-first (T036a: repo named after
  the worktree folder; T036b: guessed `deploy-alexa.yml` among three deploy workflows).
- `ff doctor` with the filled config reports exactly what is missing, one line each:
  - `adb` and `emulator` not on PATH (both installed under `%LOCALAPPDATA%\Android\Sdk`)
  - `gitleaks` not installed
  - the 8 `factory:*` labels do not exist on GitHub yet

**Not yet done — needs the maintainer:**
- Put `%LOCALAPPDATA%\Android\Sdk\platform-tools` and `...\emulator` on PATH; `winget install gitleaks`.
- Approve the GitHub writes for T035/T036: create the 8 labels on the repo, file one test
  issue from the form, let the factory research it and post its comments, then `/drop` it.
- Stages 2–7 (US3–US5) are not built; the skill blocks with `not-built` if a run reaches them.
