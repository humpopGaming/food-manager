import 'package:ff/gates.dart';
import 'package:ff/github.dart';
import 'package:ff/locks.dart';
import 'package:ff/next.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 10, 1, 12);

Issue issue({Set<String> labels = const {'factory:idea'}, bool open = true}) =>
    Issue(42, 'Per-store lists', '', labels, open, 'tony', []);

FeatureRun run(Stage s, RunState st) =>
    FeatureRun(issue: 42, slug: 's', specDir: 'specs/022-s', branch: '022-s', worktree: 'w', stage: s)
      ..forceState(st);

GateRead gate(String decision, [String notes = '']) => GateRead(
    decision, notes, decision == 'none' ? null : IssueComment(9, 'u', 'tony', '/$decision', t0), [], []);

NextAction next({
  bool configOk = true,
  FeatureRun? r,
  Issue? i,
  GateRead? g,
  LockInfo? otherSession,
  PullRequest? pr,
}) =>
    decideNext(NextInput(
        configOk: configOk, run: r, issue: i ?? issue(), gate: g, otherSession: otherSession, pr: pr));

void main() {
  test('no config → setup-needed', () {
    expect(next(configOk: false).action, 'setup-needed');
  });

  test('another session holds the issue → held-by-other-session', () {
    final a = next(otherSession: LockInfo(42, 's9', t0, null, false));
    expect(a.action, 'held-by-other-session');
    expect(a.reason, contains('s9'));
  });

  test('idea with no run → begin', () {
    expect(next().action, 'begin');
  });

  test('closed issue with no run → done, nothing to do', () {
    expect(next(i: issue(open: false)).action, 'done');
  });

  test('research running → run-stage research', () {
    final a = next(r: run(Stage.research, RunState.running));
    expect(a.action, 'run-stage');
    expect(a.stage, Stage.research);
  });

  test('research done, no command → wait-gate naming the three commands', () {
    final a = next(r: run(Stage.research, RunState.waitingGate), g: gate('none'));
    expect(a.action, 'wait-gate');
    expect(a.reason, contains('/go, /revise or /drop'));
  });

  test('wait-gate passes on rejected and ignored comments so the user sees why', () {
    final g = GateRead('none', '', null, [IssueComment(1, 'u1', 'stranger', '/go', t0)], ['/revise needs feedback']);
    final a = next(r: run(Stage.spec, RunState.waitingGate), g: g);
    expect(a.reason, contains('/revise needs feedback'));
    expect(a.reason, contains('@stranger'));
  });

  test('/go at gate 1 → run-stage spec with notes', () {
    final a = next(r: run(Stage.research, RunState.waitingGate), g: gate('go', 'offline first'));
    expect(a.action, 'run-stage');
    expect(a.stage, Stage.spec);
    expect(a.notes, 'offline first');
    expect(a.applyGate, isTrue);
  });

  test('/go at gate 2 → run-stage code', () {
    expect(next(r: run(Stage.spec, RunState.waitingGate), g: gate('go')).stage, Stage.code);
  });

  test('/revise → revise-stage (same stage) with feedback', () {
    final a = next(r: run(Stage.research, RunState.waitingGate), g: gate('revise', 'more competitors'));
    expect(a.action, 'revise-stage');
    expect(a.stage, Stage.research);
    expect(a.notes, 'more competitors');
  });

  test('/drop → drop with the reason', () {
    final a = next(r: run(Stage.spec, RunState.waitingGate), g: gate('drop', 'not worth it'));
    expect(a.action, 'drop');
    expect(a.notes, 'not worth it');
  });

  test('blocked → blocked, carrying the recorded block', () {
    final r = run(Stage.review, RunState.running)
      ..block(Blocked(code: 'stall', reason: 'x', nextAction: 'y', since: t0));
    final a = next(r: r);
    expect(a.action, 'blocked');
    expect(a.reason, 'x');
  });

  test('waiting for merge: open → wait-merge, merged → release, closed → drop', () {
    final r = run(Stage.pr, RunState.waitingMerge)..prNumber = 57;
    expect(next(r: r, pr: PullRequest(57, 'OPEN', null)).action, 'wait-merge');
    final merged = next(r: r, pr: PullRequest(57, 'MERGED', 'abc'));
    expect(merged.action, 'release');
    expect(merged.stage, Stage.release);
    final closed = next(r: r, pr: PullRequest(57, 'CLOSED', null));
    expect(closed.action, 'drop');
    expect(closed.reason, contains('closed without merging'));
  });

  test('released or dropped → done', () {
    expect(next(r: run(Stage.release, RunState.released)).action, 'done');
    expect(next(r: run(Stage.spec, RunState.dropped)).action, 'done');
  });

  test('toJson has action, stage, reason, notes', () {
    final j = next(r: run(Stage.research, RunState.running)).toJson();
    expect(j['action'], 'run-stage');
    expect(j['stage'], 'research');
    expect(j.containsKey('reason'), isTrue);
  });
}
