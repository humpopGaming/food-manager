# Stage: first-run setup (runs in this session — it needs the maintainer)

Goal: this repo gets `.claude/feature-factory.yml`, the `feature-idea.yml` issue form and the
nine `factory:*` labels, reviewed by the maintainer and merged through a normal PR.

1. `{FF} setup`. Show the maintainer `configDraft` in a yaml block and list each key in
   `todo`. For each TODO, propose a value from what you can see in the repo (CLAUDE.md,
   deploy scripts, workflows, `emulator -list-avds`) and say where it came from. Rules for the
   values:
   - `dev.api_base_url` must be the **dev** API. Never the prod one. If you cannot find a dev
     URL, ask; do not guess.
   - `release.prod_api_base_url` is only used to refuse it as a device-run URL.
   - `local_api.start` runs the API from a feature worktree, the way the repo's own local run
     does (README/CLAUDE.md/deploy scripts; check which environment binds the local port).
     `local_api.health_url` is an endpoint on this machine that answers once it is up.
     `local_api.emulator_url` is the same API as the Android emulator sees it (`10.0.2.2`).
     Check the app trusts that address's certificate before relying on HTTPS.
   - `release.dev_workflow` deploys `main` to dev on merge; `release.prod_workflow` is
     printed for the maintainer to run and never run by the factory.
     `release.build_number_offset` (and `build_number_multiplier`) must match how the dev workflow computes its build number.
   - `device.required_when_changed`: copy the files/dirs the repo's Definition of done says
     need device suites (e.g. categorisation pipeline, voice path, sync, connect flow). Every
     suite still runs every time; these are only called out in the Gate 3 summary.
2. Ask the maintainer to confirm or correct every value. Wait for the answer.
3. Create a branch from `origin/main` in a temporary worktree:
   `git worktree add -b chore/feature-factory-setup ../<repo>.worktrees/feature-factory-setup origin/main`
   and work there. Write the confirmed config to `.claude/feature-factory.yml` in it.
4. `{FF} setup --write` with `--repo-root` set to that setup worktree. It keeps your config,
   adds `.github/ISSUE_TEMPLATE/feature-idea.yml` if missing, and creates the missing labels
   on GitHub (labels are repo-wide, so this happens once).
5. `{FF} doctor` with `--repo-root` set to the setup worktree. Fix anything it reports (tool
   installs are for the maintainer — show the hint, do not install system tools yourself).
6. Commit both files (`chore: add Feature Factory config and issue form`), push the branch,
   open a PR with `gh pr create --base main`. Tell the maintainer: merge it, then run
   `/feature-factory <issue>` again. Feature worktrees branch from `origin/main`, so the
   config must be on `main` before the first feature run.
7. Stop. Do not start any feature in this invocation.
