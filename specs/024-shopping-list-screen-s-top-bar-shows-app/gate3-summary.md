## Gate 3 — #55 Shopping list screen's top bar shows app branding instead of the active list's name

### 1. What changed
- `ShoppingListPage`'s AppBar title (`_brandedTitle`) showed a hardcoded, literal `'My Lists'` string regardless of which list was open — a leftover from before multi-list support existed. It now shows `widget.list.name`, the actual open list's name, with the same `maxLines: 1` / ellipsis treatment.
- Regression test: `test/pages/shopping_list_page_title_test.dart` (rewritten from a test that previously pinned the old, buggy literal string) asserts the AppBar shows the list's real name and not `'My Lists'`. Three other existing widget tests that happened to assert the old literal were updated to assert the fixture list's real name instead.

### 2. Tests
- Unit: `flutter test` (src/FoodManager.Flutter) — pass, 643 tests.
- **Full device suite** (`integration_test/`, every suite, at `5f878ba` against the branch's API run locally): **pass** — 4 suites, 4.4 min
  | Suite | Result | Time |
  |---|---|---|
  | alexa_voice_list_option_test.dart | pass | 1.4 min |
  | categorization_accuracy_test.dart | pass | 0.9 min |
  | embedder_parity_test.dart | pass | 0.9 min |
  | shopping_list_crud_test.dart | pass | 1.3 min |
- No new feature suite (bug run, no spec).
- Areas the Definition of Done names that this change touches: none.
- Not covered by a UI test, checked by driving the emulator instead: none.
- Not run, with reason: none.

### 3. Reviews
Code quality: 0 findings. Security: 6 false positive (pre-existing lint/deprecation noise in
files this diff never touched — reasons in PIPELINE.md). Tests: 4 fix-now, all fixed —
3 of 4 by a separate merged fix (PR #56: `ff begin` now copies gitignored, maintainer-supplied
device config like `google-services.json` into every new worktree, since `git worktree add`
never did), 1 of 4 by another separate merged fix (PR #57: a pre-existing flaky double-tap
simulation in `shopping_list_crud_test.dart`, tracked as issue #54, unrelated to this bug).
Final review: 3 low findings, **capped at round 3 of 3** — none are failing tests, so printed
here in full rather than blocking:
- `shopping_list_page.dart`: the title reads `widget.list.name`, a snapshot taken when the page
  opened, rather than the already-fresher `freshList` `_load()` re-reads for exactly this
  staleness reason — if a shared list is renamed by another member while this page is open, the
  title stays stale until reopened. No local rename path reaches an open page today (rename
  lives only on Lists Home), so this is latent, not reachable yet.
- `shopping_list_page_title_test.dart`: only covers a short list name; nothing exercises the
  `maxLines: 1`/ellipsis behaviour for a long name.
- `shopping_list_page.dart`: `_brandedTitle`'s doc comment includes change-history prose
  ("previously... fixed as bug #55") that belongs in the commit/PR, not the comment.

### 4. Security
No findings. `dart analyze --fatal-infos` has 41 pre-existing info-level issues repo-wide, none
in files this diff touches (tracked separately in issue #47). `gitleaks` clean. No secrets, no
user data in logs, no endpoint or prod-API changes — this is a client-only UI string fix.

### 5. Evidence
Not available — a bug run has no feature suite/quickstart scenarios to capture screenshots for.

### 6. Backend
No server change.

### 7. After you merge
1. Deploy to Dev runs on its own (tests, dev API, smoke test, dev app to Play internal).
2. `/feature-factory 55` reruns the full device suite against that dev build.
3. If it passes, you get the Promote to Prod command for that build (the factory never
   runs it). If it fails, `main` is marked as having a known regression, other features
   are held, and a fix run starts.

Full log: [PIPELINE.md](https://github.com/humpopGaming/food-manager/blob/024-shopping-list-screen-s-top-bar-shows-app/specs/024-shopping-list-screen-s-top-bar-shows-app/PIPELINE.md)
