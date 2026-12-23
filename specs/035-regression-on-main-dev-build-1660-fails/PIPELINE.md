# Pipeline — #156 Regression on main: dev build 1660 fails the device suites

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #157, then run `/feature-factory 156` |
| **Device-test lock** | not held |
| **Links** | [issue #156](https://github.com/humpopGaming/food-manager/issues/156) · [PR #157](https://github.com/humpopGaming/food-manager/pull/157) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| A dev run accepted a local API built from another commit, so the gate could go green on stale code | security | fix-now | 1 |
| The prod refusal did not cover the per-suite URL and compared whole URLs, not hosts | security | fix-now | 1 |
| A recorded but dead or stale local API was accepted on a dev run | code-quality | fix-now | 1 |
| The new device suite could pass while /events no longer checked outcomes | code-quality | fix-now | 1 |
| The hand-off text asked for suite counts that nothing passes on | code-quality | fix-now | 1 |
| CLAUDE.md and SKILL.md still say every suite is re-run against the dev build | code-quality | fix-now | 1 |

## Timeline

### 2026-12-23 10:56 UTC — code · started

Fix run started on issue #156: Regression on main: dev build 1660 fails the device suites

### 2026-12-23 11:02 UTC — code · done

code complete

### 2026-12-23 11:22 UTC — verify · step

Full device suite (pre-merge): pass — 10 suites, 13.3 min

### 2026-12-23 11:22 UTC — verify · step

All tests and all 10 device suites pass at e5ab00b

```text
test-all.ps1 exit 0: .NET 1060, Flutter 1835 passed. ff: 348 passed. Full device suite pre-merge at e5ab00b: pass, 10 suites, 13.3 min.

```

### 2026-12-23 11:23 UTC — verify · done

verify complete

### 2026-12-23 11:23 UTC — review · started

Fix round 1 of 3

### 2026-12-23 11:23 UTC — review · done

review complete

### 2026-12-23 11:24 UTC — fix · done

fix complete

### 2026-12-23 11:24 UTC — pr · done

pr complete
