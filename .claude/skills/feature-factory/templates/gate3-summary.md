## Gate 3 — #{issue} {title}

<!-- If `ff main-health` shows an open issue and this is not the fix run, put this first:
> **HELD — do not merge yet.** `main` fails the device suites on dev (#<n>). Every feature
> waits until that fix is merged and dev passes again.
-->

### 1. What changed
<from spec.md user stories, one line each>

### 2. Tests
- Unit / widget / .NET: <command → pass/fail, one line each>; coverage <n>% (lcov)
- **Full device suite** (`{config.device.suites}`, every suite, at `<sha7>` against the
  branch's API run locally): **<pass>** — <n> suites, <m> min
  | Suite | Result | Time |
  |---|---|---|
  | <suite> | pass | 1.2 min |
- New suite for this feature: `<integration_test/slug_test.dart>` (<n> scenarios)
- Areas the Definition of done names that this change touches: <affectedAreas or "none">
- Not covered by a UI test, checked by driving the emulator instead: <list with why, or "none">
- Not run, with reason: <list, or "none">

### 3. Reviews
Code quality, UX/accessibility and final review: <n> fix-now (all fixed) · <n> out of scope
(follow-up issues: #…) · <n> false positive (reasons in PIPELINE.md). Rounds used: <r> of
{config.fix_loop.cap}. <If capped: every remaining finding in full.>

### 4. Security
<findings and triage; static analysis and secret scan results>

### 5. Evidence
<per scenario: 1.0-light · 1.0-dark · 2.0-light · 2.0-dark screenshots, or why not available>

### 6. Backend
<"No server change." or: what changed, that the device suite ran against the branch's API
locally (not dev AWS), and the backward-compatibility statement from spec.md.
Infra changed: the terraform plan/apply commands the maintainer runs.>

### 7. After you merge
1. Deploy to Dev runs on its own (tests, dev API, smoke test, dev app to Play internal).
2. `/feature-factory {issue}` reruns the full device suite against that dev build.
3. If it passes, you get the Promote to Prod command for that build (the factory never
   runs it). If it fails, `main` is marked as having a known regression, other features
   are held, and a fix run starts.

Full log: [PIPELINE.md](<url>)
