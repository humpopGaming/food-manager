import 'dart:io';

import 'package:ff/cli.dart';
import 'package:ff/commands.dart';
import 'package:ff/github.dart';
import 'package:ff/pipeline_md.dart';
import 'package:ff/process.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_github.dart';
import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory root;
late String repo;
late String wt;
late FakeGitHub gh;
late FakeProcessRunner proc;
const specDir = 'specs/022-per-store-lists';

String get stateDir => '$wt/$specDir';
FeatureRun state() => RunStateStore.load(stateDir)!;

Future<CliResult> ff(List<String> args, {String session = 's1'}) => Cli(buildCommands(github: (_) => gh))
    .run([...args, '--session', session], CliContext(repoRoot: repo, proc: proc, clock: FakeClock()));

void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('ff_cmd_');
    final r = root.path.replaceAll(r'\', '/');
    repo = '$r/app';
    wt = '$r/app.worktrees/022-per-store-lists';
    File('$repo/.claude/feature-factory.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync(fullConfigYaml.replaceFirst('../food-manager.worktrees', '../app.worktrees'));
    RunStateStore.save(stateDir, FeatureRun(
        issue: 42, slug: 'per-store-lists', specDir: specDir, branch: '022-per-store-lists', worktree: wt)
      ..addEvent(Event(at: DateTime.utc(2026, 10, 1), stage: Stage.research, kind: 'started', text: 'go')));
    gh = FakeGitHub()..addIssue(42, 'Per-store lists');
    proc = FakeProcessRunner()
      ..on('git rev-parse --git-common-dir', ProcResult(0, '$r/common\n'))
      ..on('git', const ProcResult(0))
      ..on('git diff --cached --quiet', const ProcResult(1))
      ..on('git rev-parse HEAD', const ProcResult(0, 'sha1\n'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  group('stage-done', () {
    test('research → waiting at gate 1, label, one status comment, log re-rendered', () async {
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'research']);
      expect(r.exitCode, 0, reason: r.output);
      expect(state().state, RunState.waitingGate);
      expect(state().timeline.last.kind, 'done');
      expect(gh.issues[42]!.labels, contains('factory:research-done'));
      expect(gh.issues[42]!.labels, isNot(contains('factory:idea')));
      expect(gh.marked(42, 'status'), hasLength(1));
      expect(File('$stateDir/PIPELINE.md').readAsStringSync(), contains('WAITING for your decision'));
      expect(state().statusCommentId, gh.marked(42, 'status').single.id);
    });

    test('saving twice edits the status comment, never posts a second one', () async {
      await ff(['event', '--issue', '42', '--stage', 'research', '--kind', 'step', '--text', 'a']);
      await ff(['event', '--issue', '42', '--stage', 'research', '--kind', 'step', '--text', 'b']);
      expect(gh.marked(42, 'status'), hasLength(1));
      expect(gh.writes.where((w) => w.startsWith('post:status')), hasLength(1));
    });

    test('code/verify/review/fix advance the stage and keep running', () async {
      File('$wt/src/FoodManager.Flutter/integration_test/per_store_lists_test.dart').createSync(recursive: true);
      final run = state()
        ..stage = Stage.code
        ..addEvent(Event(at: DateTime.utc(2026), stage: Stage.code, kind: 'started', text: ''));
      RunStateStore.save(stateDir, run);
      await ff(['stage-done', '--issue', '42', '--stage', 'code']);
      expect(state().stage, Stage.verify);
      expect(state().state, RunState.running);
    });

    test('pr needs --pr and waits for merge', () async {
      RunStateStore.save(stateDir, state()
        ..stage = Stage.pr
        ..regression = (RegressionRun(target: 'pre-merge', sha: 'sha1', url: 'u', suites: ['a_test.dart'],
            startedAt: DateTime.utc(2026))
          ..record(SuiteResult('a_test.dart', passed: true, durationMs: 1))));
      expect((await ff(['stage-done', '--issue', '42', '--stage', 'pr'])).exitCode, 1);
      await ff(['stage-done', '--issue', '42', '--stage', 'pr', '--pr', '57']);
      expect(state().state, RunState.waitingMerge);
      expect(state().prNumber, 57);
      expect(gh.issues[42]!.labels, contains('factory:ready-to-merge'));
    });

    test('wrong stage is a usage error and changes nothing', () async {
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'spec']);
      expect(r.exitCode, 1);
      expect(r.json['error'], contains('current stage is research'));
      expect(state().state, RunState.running);
    });
  });

  test('event appends to the timeline with details from a file', () async {
    File('${root.path}/d.txt').writeAsStringSync('line1\nline2');
    await ff(['event', '--issue', '42', '--stage', 'research', '--kind', 'step',
        '--text', 'fetched 3 pages', '--details-file', '${root.path}/d.txt']);
    expect(state().timeline.last.text, 'fetched 3 pages');
    expect(state().timeline.last.details, 'line1\nline2');
  });

  test('block → exit 2, factory:blocked, reason in log with a working anchor; unblock clears', () async {
    final r = await ff(['block', '--issue', '42', '--code', 'no-network', '--reason', 'firecrawl unreachable',
        '--next', 'check your connection, then /feature-factory 42']);
    expect(r.exitCode, 2);
    expect(state().state, RunState.blocked);
    expect(gh.issues[42]!.labels, containsAll(['factory:idea', 'factory:blocked']));
    final ev = state().timeline.last;
    expect(ev.kind, 'blocked');
    expect(state().blocked!.detailRef, '#${anchorFor(ev)}');
    expect(anchorFor(ev), '2026-10-01-1200-utc--research--blocked');
    final u = await ff(['unblock', '--issue', '42']);
    expect(u.exitCode, 0);
    expect(state().state, RunState.running);
    expect(gh.issues[42]!.labels, isNot(contains('factory:blocked')));
  });

  test('comment posts a marked comment once and edits it after', () async {
    final body = '${root.path}/b.md';
    File(body).writeAsStringSync('Verdict: build');
    await ff(['comment', '--issue', '42', '--kind', 'research', '--body-file', body]);
    File(body).writeAsStringSync('Verdict: reshape');
    final r = await ff(['comment', '--issue', '42', '--kind', 'research', '--body-file', body]);
    expect(gh.marked(42, 'research'), hasLength(1));
    expect(gh.marked(42, 'research').single.body, contains('reshape'));
    expect(r.json['commentId'], gh.marked(42, 'research').single.id);
  });

  test('comment --on-pr targets the PR', () async {
    RunStateStore.save(stateDir, state()..prNumber = 57);
    gh.addIssue(57, 'PR');
    File('${root.path}/g.md').writeAsStringSync('summary');
    await ff(['comment', '--issue', '42', '--kind', 'gate3', '--body-file', '${root.path}/g.md', '--on-pr']);
    expect(gh.marked(57, 'gate3'), hasLength(1));
  });

  test('commit-log commits the spec folder in the worktree and pushes the branch', () async {
    final r = await ff(['commit-log', '--issue', '42', '-m', 'docs: research brief']);
    expect(r.json['sha'], 'sha1');
    final inWt = proc.calls.where((c) => c.cwd == wt).map((c) => c.line).toList();
    expect(inWt, containsAllInOrder([
      'git add -- $specDir',
      'git commit -q -m docs: research brief',
      'git push -q -u origin 022-per-store-lists',
    ]));
  });

  test('drop closes the issue, labels it, keeps the reason, removes worktree and branch', () async {
    RunStateStore.save(stateDir, state()..forceState(RunState.waitingGate));
    proc.on('git push origin --delete', const ProcResult(1, '', 'remote ref does not exist'));
    final r = await ff(['drop', '--issue', '42', '--reason', 'not worth it']);
    expect(r.exitCode, 0, reason: r.output);
    expect(gh.issues[42]!.open, isFalse);
    expect(gh.issues[42]!.labels, contains('factory:dropped'));
    expect(gh.marked(42, 'status').single.body, contains('not worth it'));
    expect(proc.called('git worktree remove $wt'), isTrue);
    expect(proc.called('git branch -D 022-per-store-lists'), isTrue);
    final removal = proc.calls.firstWhere((c) => c.line.startsWith('git worktree remove'));
    expect(removal.cwd, repo);
  });

  test('gate reads the decision without changing anything', () async {
    await ff(['stage-done', '--issue', '42', '--stage', 'research']);
    gh.comment(42, '/go keep it small');
    final r = await ff(['gate', '--issue', '42']);
    expect(r.json['decision'], 'go');
    expect(r.json['notes'], 'keep it small');
    expect(state().state, RunState.waitingGate);
  });

  test('next records /go once and moves to spec', () async {
    await ff(['stage-done', '--issue', '42', '--stage', 'research']);
    gh.comment(42, '/go keep it small');
    final r = await ff(['next', '--issue', '42']);
    expect(r.json['action'], 'run-stage');
    expect(r.json['stage'], 'spec');
    expect(state().stage, Stage.spec);
    expect(state().gates.single.notes, 'keep it small');
    final again = await ff(['next', '--issue', '42']);
    expect(again.json['action'], 'run-stage');
    expect(state().gates, hasLength(1));
  });

  test('next for the spec stage hands back the Q&A already answered', () async {
    RunStateStore.save(stateDir, state()
      ..stage = Stage.spec
      ..addEvent(Event(at: DateTime.utc(2026, 10, 1, 13), stage: Stage.spec, kind: 'qa',
          text: 'Q: Per store or per aisle? A: Per store')));
    final r = await ff(['next', '--issue', '42']);
    expect(r.json['action'], 'run-stage');
    expect(r.json['qa'], ['Q: Per store or per aisle? A: Per store']);
  });

  test('next for the code stage says which task to resume at', () async {
    RunStateStore.save(stateDir, state()..stage = Stage.code);
    File('$stateDir/tasks.md').writeAsStringSync('- [x] T001 a\n- [ ] T002 b\n');
    final r = await ff(['next', '--issue', '42']);
    expect(r.json['resumeTask'], 'T002');
    expect((r.json['run'] as Map)['featureSuite'], 'integration_test/per_store_lists_test.dart');
  });

  test('next holds a ready PR while an issue has factory:main-regression', () async {
    RunStateStore.save(stateDir, state()
      ..stage = Stage.pr
      ..prNumber = 57
      ..forceState(RunState.waitingMerge));
    gh.prs[57] = PullRequest(57, 'OPEN', null);
    gh.addIssue(77, 'Regression on main', labels: {'factory:main-regression'});
    final r = await ff(['next', '--issue', '42']);
    expect(r.json['action'], 'held');
    expect(r.json['reason'], contains('#77'));
    expect(gh.marked(42, 'status').single.body, contains('Do not merge PR #57 yet'));
  });

  test('next with no config says setup-needed', () async {
    File('$repo/.claude/feature-factory.yml').deleteSync();
    final r = await ff(['next', '--issue', '42']);
    expect(r.exitCode, 0);
    expect(r.json['action'], 'setup-needed');
  });

  group('lock', () {
    test('device lock held by another issue blocks this run with the holder named', () async {
      final other = await ff(['lock', 'acquire', '--kind', 'device', '--issue', '43']);
      expect(other.json['acquired'], isTrue);
      final r = await ff(['lock', 'acquire', '--kind', 'device', '--issue', '42']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'lock-held');
      expect(state().blocked!.reason, contains('#43'));
    });

    test('run lock: another session is refused, same session re-acquires, release frees it', () async {
      expect((await ff(['lock', 'acquire', '--kind', 'run', '--issue', '42'])).json['acquired'], isTrue);
      final other = await ff(['lock', 'acquire', '--kind', 'run', '--issue', '42'], session: 's2');
      expect(other.json['acquired'], isFalse);
      expect((await ff(['lock', 'release', '--kind', 'run', '--issue', '42'])).json['released'], isTrue);
      expect((await ff(['lock', 'show', '--kind', 'run', '--issue', '42'])).json['holder'], isNull);
    });

    test('take-over replaces a dead session and says who it replaced', () async {
      await ff(['lock', 'acquire', '--kind', 'run', '--issue', '42'], session: 'dead');
      final r = await ff(['lock', 'take-over', '--kind', 'run', '--issue', '42'], session: 'new');
      expect(r.json['acquired'], isTrue);
      expect((r.json['replaced'] as Map)['sessionId'], 'dead');
      expect(((await ff(['lock', 'show', '--kind', 'run', '--issue', '42'])).json['holder'] as Map)['sessionId'],
          'new');
    });
  });
}
