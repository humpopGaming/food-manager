import 'package:ff/github.dart';
import 'package:ff/locks.dart';
import 'package:ff/run_state.dart';
import 'package:ff/status.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 10, 2, 9);

FeatureRun run(int issue, Stage s, RunState st, {RunKind kind = RunKind.feature}) =>
    FeatureRun(issue: issue, slug: 's$issue', specDir: 'specs/0$issue-s', branch: '0$issue-s', worktree: 'w',
        stage: s, kind: kind)
      ..forceState(st);

StatusReport report({
  List<FeatureRun> runs = const [],
  List<IssueSummary> open = const [],
  LockInfo? lock,
  IssueSummary? red,
  int? localApiIssue,
}) =>
    buildStatus(
        runs: runs, openIssues: open, deviceLock: lock, mainRegression: red, localApiIssue: localApiIssue,
        repoUrl: 'https://github.com/o/r');

void main() {
  test('one entry per run with stage, state, why and next', () {
    final r = report(runs: [run(42, Stage.research, RunState.waitingGate)], open: [
      IssueSummary(42, 'Per-store lists', {'factory:research-done'}),
    ]);
    final f = r.features.single;
    expect(f.issue, 42);
    expect(f.title, 'Per-store lists');
    expect(f.stage, 'research');
    expect(f.state, 'WAITING for your decision');
    expect(f.why, '—');
    expect(f.next, contains('/go'));
    expect(f.log, 'https://github.com/o/r/blob/042-s/specs/042-s/PIPELINE.md');
  });

  test('a blocked run names the reason and links its detail', () {
    final b = run(43, Stage.fix, RunState.running)
      ..block(Blocked(code: 'stall', reason: 'ux finding survived 2 rounds', nextAction: 'fix by hand',
          detailRef: '#x', since: t0));
    final f = report(runs: [b]).features.single;
    expect(f.state, startsWith('BLOCKED'));
    expect(f.why, contains('ux finding survived 2 rounds'));
    expect(f.why, contains('PIPELINE.md#x'));
    expect(f.next, 'fix by hand');
  });

  test('ideas filed but not started are listed with the command to start them', () {
    final r = report(open: [
      IssueSummary(50, 'Dark mode', {'factory:idea'}),
      IssueSummary(51, 'Unrelated bug', {'bug'}),
    ]);
    expect(r.ideas.map((i) => i.number), [50]);
    expect(r.toJson()['ideas'], [{'issue': 50, 'title': 'Dark mode', 'next': '/feature-factory 50'}]);
  });

  test('main health comes first and held features say so', () {
    final ready = run(42, Stage.pr, RunState.waitingMerge)..prNumber = 57;
    final fix = run(77, Stage.verify, RunState.running, kind: RunKind.fix);
    final r = report(runs: [ready, fix], red: IssueSummary(77, 'Regression on main: dev build 142', {}));
    final j = r.toJson();
    expect(j.keys.first, 'mainRegression');
    expect(j['mainRegression'], {
      'issue': 77,
      'title': 'Regression on main: dev build 142',
      'note': 'every feature is held at Gate 3 until #77 is fixed and dev passes again',
    });
    expect(r.features.firstWhere((f) => f.issue == 42).state, 'HELD — main has a known regression (#77)');
    expect(r.features.firstWhere((f) => f.issue == 77).state, 'RUNNING');
  });

  test('device lock shows holder and since; a stale one suggests unlock', () {
    final fresh = report(lock: LockInfo(42, 's1', t0, false));
    expect(fresh.deviceLock, 'held by #42 since 2026-10-02 09:00 UTC');
    final stale = report(lock: LockInfo(42, 's1', t0, true));
    expect(stale.deviceLock, contains('STALE, see /feature-factory unlock'));
    expect(report().deviceLock, 'not held');
  });

  test('finished runs are left out', () {
    final r = report(runs: [run(40, Stage.release, RunState.released), run(41, Stage.spec, RunState.dropped)]);
    expect(r.features, isEmpty);
  });

  test('a local API left running is shown with its feature', () {
    expect(report(localApiIssue: 42).toJson()['localApi'], 'running for #42');
    expect(report().toJson()['localApi'], 'not running');
  });
}
