import 'package:ff/pipeline_md.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 10, 1, 12, 5);

FeatureRun base() => FeatureRun(
    issue: 42, slug: 'per-store-lists', specDir: 'specs/022-per-store-lists',
    branch: '022-per-store-lists', worktree: 'w');

const view = PipelineView(title: 'Per-store lists', repoUrl: 'https://github.com/o/r');

void main() {
  test('golden: fresh run', () {
    final r = base()..addEvent(Event(at: t0, stage: Stage.research, kind: 'started', text: 'Research started'));
    expect(renderPipelineMd(r, view), '''
# Pipeline — #42 Per-store lists

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | research |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 42` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #42](https://github.com/o/r/issues/42) |

## Gate decisions

None yet.

## Fix loop

No findings yet.

## Timeline

### 2026-10-01 12:05 UTC — research · started

Research started
''');
  });

  test('waiting at a gate says exactly what to comment', () {
    final r = base()..forceState(RunState.waitingGate);
    expect(renderPipelineMd(r, view), contains(
        '| **Next** | Comment `/go`, `/revise <feedback>` or `/drop <reason>` on issue #42, then run `/feature-factory 42` |'));
    expect(renderPipelineMd(r, view), contains('| **State** | WAITING for your decision |'));
  });

  test('blocked shows since, why, next and links the detail', () {
    final r = base()
      ..stage = Stage.fix
      ..fixLoop.round = 2
      ..block(Blocked(code: 'stall', reason: 'ux finding survived 2 rounds', nextAction: 'fix by hand',
          detailRef: '#round-2', since: t0));
    final md = renderPipelineMd(r, view.copyWith(cap: 3));
    expect(md, contains('| **Stage** | fix — round 2 of 3 |'));
    expect(md, contains('| **State** | BLOCKED since 2026-10-01 12:05 UTC |'));
    expect(md, contains('| **Why** | ux finding survived 2 rounds ([details](#round-2)) |'));
    expect(md, contains('| **Next** | fix by hand |'));
  });

  test('waiting for merge names the PR', () {
    final r = base()
      ..stage = Stage.pr
      ..prNumber = 57
      ..forceState(RunState.waitingMerge);
    final md = renderPipelineMd(r, view);
    expect(md, contains('| **Next** | Review and merge PR #57, then run `/feature-factory 42` |'));
    expect(md, contains('[PR #57](https://github.com/o/r/pull/57)'));
  });

  test('held: says why and does not ask for a merge', () {
    final r = base()
      ..stage = Stage.pr
      ..prNumber = 57
      ..forceState(RunState.waitingMerge);
    final md = renderPipelineMd(r, view.copyWith(held: 77));
    expect(md, contains('| **State** | HELD — main has a known regression (#77) |'));
    expect(md, contains('| **Next** | Do not merge PR #57 yet. Fix main first: run `/feature-factory 77`, '
        'then `/feature-factory 42` |'));
  });

  test('links only list files that exist', () {
    final md = renderPipelineMd(base(), view.copyWith(files: {'market-research.md', 'spec.md'}));
    expect(md, contains('[research](market-research.md) · [spec](spec.md)'));
    expect(md, isNot(contains('plan.md')));
  });

  test('lock line shows holder', () {
    final md = renderPipelineMd(base(), view.copyWith(lock: 'held by #43 since 11:00, dev = 023-x'));
    expect(md, contains('| **Device-test lock** | held by #43 since 11:00, dev = 023-x |'));
  });

  test('gate decisions and findings are tabulated', () {
    final r = base()
      ..gates.add(GateDecision(gate: 1, command: 'go', notes: 'focus | offline', author: 'tony',
          commentUrl: 'https://x/c/9', commentId: 9, at: t0))
      ..fixLoop.findings.add(Finding(fingerprint: 'f', source: 'ux', severity: 'high',
          summary: 'No label', triage: 'fix-now', seenInRounds: [1, 2]));
    final md = renderPipelineMd(r, view);
    expect(md, contains('| 1 | /go | @tony | focus \\| offline | [comment](https://x/c/9) |'));
    expect(md, contains('| No label | ux | fix-now | 1, 2 |'));
  });

  test('details are fenced and capped at 40 lines', () {
    final details = List.generate(55, (i) => 'line $i').join('\n');
    final r = base()..addEvent(Event(at: t0, stage: Stage.verify, kind: 'step', text: 'tests failed', details: details));
    final md = renderPipelineMd(r, view);
    expect(md, contains('```text\nline 0\n'));
    expect(md, contains('line 39\n… 15 more lines (see the command output)\n```'));
    expect(md, isNot(contains('line 40\n')));
  });

  test('timeline events get anchors matching detailRef style', () {
    final r = base()..addEvent(Event(at: t0, stage: Stage.fix, kind: 'started', text: 'Round 2', details: null));
    expect(renderPipelineMd(r, view), contains('### 2026-10-01 12:05 UTC — fix · started'));
  });

  test('status comment = marker + status table + link to the full log', () {
    final c = renderStatusComment(base(), view);
    expect(c, startsWith('<!-- feature-factory:status -->\n'));
    expect(c, contains('| **Stage** | research |'));
    expect(c, contains(
        'Full log: [PIPELINE.md](https://github.com/o/r/blob/022-per-store-lists/specs/022-per-store-lists/PIPELINE.md)'));
    expect(c, isNot(contains('## Timeline')));
  });
}
