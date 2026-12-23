import 'dart:convert';
import 'dart:io';

import 'package:ff/cli.dart';
import 'package:ff/commands.dart';
import 'package:ff/dev_runs.dart';
import 'package:ff/github.dart';
import 'package:ff/labels.dart';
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
late String common;
late FakeGitHub gh;
late FakeProcessRunner proc;
late FakeClock clock;
/// Something not started by the factory answers the API port.
var portBusy = false;
const specDir = 'specs/022-per-store-lists';
const flutter = 'src/FoodManager.Flutter';

String get stateDir => '$wt/$specDir';
FeatureRun state() => RunStateStore.load(stateDir)!;
void save(FeatureRun r) => RunStateStore.save(stateDir, r);

Future<CliResult> ff(List<String> args, {String session = 's1'}) =>
    Cli(buildCommands(github: (_) => gh)).run([...args, '--session', session], CliContext(
      repoRoot: repo,
      proc: proc,
      clock: clock,
      probe: (_) async => portBusy || proc.started.keys.any((p) => !proc.killed.contains(p)),
      delay: (d) async => clock.advance(d),
    ));

void suite(String name) => File('$wt/$flutter/integration_test/$name')
  ..createSync(recursive: true)
  ..writeAsStringSync('void main() {}');

WorkflowRun devRun(int number, String sha, {String status = 'completed', String conclusion = 'success'}) =>
    WorkflowRun(9000 + number, number, status, conclusion, sha, 'https://github.com/o/r/actions/runs/${9000 + number}');

Future<void> deviceReady() async {
  expect((await ff(['lock', 'acquire', '--kind', 'device', '--issue', '42'])).json['acquired'], isTrue);
}


void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('ff_stage_');
    final r = root.path.replaceAll(r'\', '/');
    repo = '$r/app';
    wt = '$r/app.worktrees/022-per-store-lists';
    common = '$r/common';
    File('$repo/.claude/feature-factory.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync(fullConfigYaml.replaceFirst('../food-manager.worktrees', '../app.worktrees'));
    save(FeatureRun(issue: 42, slug: 'per-store-lists', specDir: specDir, branch: '022-per-store-lists', worktree: wt)
      ..addEvent(Event(at: DateTime.utc(2026, 10, 1), stage: Stage.research, kind: 'started', text: 'go')));
    suite('shopping_list_crud_test.dart');
    suite('per_store_lists_test.dart');
    gh = FakeGitHub()..addIssue(42, 'Per-store lists');
    clock = FakeClock();
    portBusy = false;
    proc = FakeProcessRunner()
      ..on('git rev-parse --git-common-dir', ProcResult(0, '$common\n'))
      ..on('git', const ProcResult(0))
      ..on('git diff --cached --quiet', const ProcResult(1))
      ..on('git rev-parse HEAD', const ProcResult(0, 'sha1\n'))
      ..on('adb devices', const ProcResult(0, 'List of devices attached\nemulator-5554\tdevice\n'))
      ..on('adb -s emulator-5554 shell getprop sys.boot_completed', const ProcResult(0, '1'))
      ..on('flutter test', const ProcResult(0, 'All tests passed!'));

  });
  tearDown(() => root.deleteSync(recursive: true));

  group('local-api', () {
    test('start runs in the feature worktree and reports the emulator URL', () async {
      final r = await ff(['local-api', 'start', '--issue', '42']);
      expect(r.exitCode, 0, reason: r.output);
      expect(r.json['url'], 'https://10.0.2.2:5001');
      expect(proc.startedCwd.values.single, wt);
    });

    test('a port already answering blocks the run and starts nothing', () async {
      portBusy = true;
      final r = await ff(['local-api', 'start', '--issue', '42']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'local-api-port-busy');
      expect(proc.started, isEmpty);
    });

    test('stop kills it', () async {
      await ff(['local-api', 'start', '--issue', '42']);
      final r = await ff(['local-api', 'stop', '--issue', '42']);
      expect(r.json['stopped'], isTrue);
      expect(proc.killed, hasLength(1));
    });
  });

  group('regression', () {
    Future<void> apiRunning() async {
      expect((await ff(['local-api', 'start', '--issue', '42'])).exitCode, 0);
    }

    test('needs the device lock', () async {
      final r = await ff(['regression', '--issue', '42', '--target', 'pre-merge']);
      expect(r.exitCode, 1);
      expect(r.json['error'], contains('lock acquire --kind device'));
    });

    test('pre-merge needs the local API running for this feature', () async {
      await deviceReady();
      final r = await ff(['regression', '--issue', '42', '--target', 'pre-merge']);
      expect(r.exitCode, 1);
      expect(r.json['error'], contains('local-api start'));
    });

    test('runs every suite at HEAD against the local API and records the pass', () async {
      await deviceReady();
      await apiRunning();
      final r = await ff(['regression', '--issue', '42', '--target', 'pre-merge']);
      expect(r.exitCode, 0, reason: r.output);
      expect(r.json['result'], 'pass');
      expect(r.json['sha'], 'sha1');
      expect((r.json['suites'] as List).map((s) => (s as Map)['suite']), [
        'integration_test/per_store_lists_test.dart',
        'integration_test/shopping_list_crud_test.dart',
      ]);
      expect(proc.lines.where((l) => l.startsWith('flutter test')).first,
          contains('--dart-define=API_BASE_URL=https://10.0.2.2:5001'));
      expect(state().regression!.result, 'pass');
      expect(state().timeline.last.text, startsWith('Full device suite (pre-merge): pass'));
    });

    test('a failing suite is reported with its output; the command still exits 0 (it feeds the fix loop)', () async {
      proc.on('flutter test --flavor dev integration_test/shopping_list_crud_test.dart',
          const ProcResult(1, 'Expected: 2\n  Actual: 1'));
      await deviceReady();
      await apiRunning();
      final r = await ff(['regression', '--issue', '42', '--target', 'pre-merge']);
      expect(r.exitCode, 0);
      expect(r.json['result'], 'fail');
      final failed = (r.json['failed'] as List).single as Map;
      expect(failed['suite'], 'integration_test/shopping_list_crud_test.dart');
      expect(failed['failure'], contains('Actual: 1'));
      expect(failed['lastPassedOnMain'], isNull);
    });

    test('a suite that passed on an earlier dev build is flagged as broken since then', () async {
      DevRuns(common, clock).record(build: 140, sha: 'abc1234', passed: true,
          suites: ['integration_test/shopping_list_crud_test.dart'], issue: 1);
      proc.on('flutter test --flavor dev integration_test/shopping_list_crud_test.dart', const ProcResult(1, 'x'));
      await deviceReady();
      await apiRunning();
      final r = await ff(['regression', '--issue', '42', '--target', 'pre-merge']);
      expect(((r.json['failed'] as List).single as Map)['lastPassedOnMain'], 'build 140 (abc1234)');
    });

    group('dev target', () {
      setUp(() {
        save(state()
          ..stage = Stage.release
          ..prNumber = 57
          ..devRun = DevRun(mergeSha: 'sha1', build: 142, sha: 'sha1', runUrl: 'https://run/1'));
      });

      test('runs against the dev API, records the build, clears main health', () async {
        gh.addIssue(77, 'Regression on main', labels: {mainRegressionLabel});
        await deviceReady();
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.exitCode, 0, reason: r.output);
        expect(r.json['result'], 'pass');
        expect(proc.lines.where((l) => l.startsWith('flutter test')).first,
            contains('--dart-define=API_BASE_URL=https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com'));
        expect(state().devRun!.result, 'pass');
        expect(DevRuns(common, clock).forBuild(142)!.passed, isTrue);
        expect(gh.issues[77]!.open, isFalse);
      });

      test('a failure opens the main-regression issue and says so', () async {
        proc.on('flutter test --flavor dev integration_test/per_store_lists_test.dart', const ProcResult(1, 'boom'));
        await deviceReady();
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.json['result'], 'fail');
        final n = (r.json['mainRegression'] as Map)['issue'] as int;
        expect(gh.issues[n]!.labels, contains(mainRegressionLabel));
        expect(state().devRun!.result, 'fail');
      });

      test('a suite that needs the local API is not run, or skipped, until that API is up', () async {
        suite('needs_local_api_test.dart');
        await deviceReady();
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.exitCode, 1);
        expect(r.json['error'], allOf(contains('local-api start'), contains('needs_local_api_test.dart')));
        expect(proc.lines.where((l) => l.startsWith('flutter test')), isEmpty);
        expect(state().devRun!.result, 'pending');
      });

      test('refuses a local API still running from another commit', () async {
        suite('needs_local_api_test.dart');
        await deviceReady();
        proc.on('git rev-parse HEAD', const ProcResult(0, 'branch-sha\n'));
        await apiRunning();
        proc.on('git rev-parse HEAD', const ProcResult(0, 'sha1\n'));
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.exitCode, 1);
        expect(r.json['error'], contains('local-api start'));
        expect(proc.lines.where((l) => l.startsWith('flutter test')), isEmpty);
      });

      test('refuses a local API that is recorded but no longer answers', () async {
        suite('needs_local_api_test.dart');
        await deviceReady();
        await apiRunning();
        proc.killed.addAll(proc.started.keys);
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.exitCode, 1);
        expect(state().devRun!.result, 'pending', reason: 'a dead API is not a regression on main');
      });

      test('with the local API up, every suite runs and the report says which API each one used', () async {
        suite('needs_local_api_test.dart');
        await deviceReady();
        await apiRunning();
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.json['result'], 'pass', reason: r.output);
        final urls = {for (final s in r.json['suites'] as List) (s as Map)['suite']: s['url']};
        expect(urls, hasLength(3));
        expect(urls['integration_test/needs_local_api_test.dart'], 'https://10.0.2.2:5001');
        expect(urls['integration_test/per_store_lists_test.dart'], contains('1x1afs3tg3'));
        expect(state().timeline.last.text, contains('1 against the local API: needs_local_api_test.dart'));
      });

      test('refuses when HEAD is not the dev build commit', () async {
        save(state()..devRun = DevRun(build: 142, sha: 'other', result: 'pending'));
        await deviceReady();
        final r = await ff(['regression', '--issue', '42', '--target', 'dev']);
        expect(r.exitCode, 1);
        expect(r.json['error'], contains('dev-run'));
      });
    });
  });

  group('fix loop', () {
    String findingsFile(List<Map<String, Object?>> items) {
      final f = File('${root.path}/f${DateTime.now().microsecondsSinceEpoch}.json')..writeAsStringSync(jsonEncode(items));
      return f.path;
    }

    Map<String, Object?> f(String s) =>
        {'source': 'ux', 'severity': 'high', 'summary': s, 'file': 'lib/a.dart', 'triage': 'fix-now'};

    setUp(() => save(state()..stage = Stage.fix));

    test('round then findings returns what to fix now', () async {
      expect((await ff(['round', '--issue', '42'])).json['round'], 1);
      final r = await ff(['findings', '--issue', '42', '--add-file', findingsFile([f('No label')])]);
      expect(r.exitCode, 0, reason: r.output);
      expect((r.json['fixNow'] as List), hasLength(1));
      expect(state().fixLoop.findings, hasLength(1));
    });

    test('the same finding in two rounds blocks with a stall', () async {
      await ff(['round', '--issue', '42']);
      await ff(['findings', '--issue', '42', '--add-file', findingsFile([f('No label')])]);
      await ff(['round', '--issue', '42']);
      final r = await ff(['findings', '--issue', '42', '--add-file', findingsFile([f('No label')])]);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'stall');
      expect(state().blocked!.reason, contains('No label'));
    });

    test('a bad triage is a usage error and changes nothing', () async {
      await ff(['round', '--issue', '42']);
      final r = await ff(['findings', '--issue', '42', '--add-file',
          findingsFile([{...f('x'), 'source': 'tests', 'triage': 'false-positive', 'triageReason': 'flaky'}])]);
      expect(r.exitCode, 1);
      expect(r.json['error'], contains('fix-now'));
      expect(state().fixLoop.findings, isEmpty);
    });

    test('round stops at the cap', () async {
      for (var i = 0; i < 3; i++) {
        await ff(['round', '--issue', '42']);
      }
      final r = await ff(['round', '--issue', '42']);
      expect(r.json['round'], 3);
      expect(r.json['capped'], isTrue);
    });
  });

  group('gates on the device suite', () {
    test('stage-done code needs the feature\'s own suite', () async {
      File('$wt/$flutter/integration_test/per_store_lists_test.dart').deleteSync();
      save(state()..stage = Stage.code);
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'code']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'feature-suite-missing');
      expect(state().blocked!.reason, contains('integration_test/per_store_lists_test.dart'));
    });

    test('stage-done code passes once the suite exists; a fix run does not need one', () async {
      save(state()..stage = Stage.code);
      expect((await ff(['stage-done', '--issue', '42', '--stage', 'code'])).exitCode, 0);
    });

    test('open-pr is refused until the full suite passed at HEAD', () async {
      save(state()..stage = Stage.pr);
      File('${root.path}/body.md').writeAsStringSync('summary');
      final r = await ff(['open-pr', '--issue', '42', '--title', 'Per-store lists', '--body-file', '${root.path}/body.md']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'tests-failing');
      expect(gh.prBranches, isEmpty);
    });

    test('open-pr opens it once, with the Gate 3 summary on the PR', () async {
      save(state()
        ..stage = Stage.pr
        ..regression = (RegressionRun(target: 'pre-merge', sha: 'sha1', url: 'u',
            suites: ['a_test.dart'], startedAt: clock.now())
          ..record(SuiteResult('a_test.dart', passed: true, durationMs: 1))));
      File('${root.path}/body.md').writeAsStringSync('summary');
      final args = ['open-pr', '--issue', '42', '--title', 'Per-store lists', '--body-file', '${root.path}/body.md'];
      final r = await ff(args);
      expect(r.exitCode, 0, reason: r.output);
      final pr = r.json['pr'] as int;
      expect(gh.marked(pr, 'gate3'), hasLength(1));
      expect((await ff(args)).json['pr'], pr);
      expect(gh.prBranches, hasLength(1));
    });

    RegressionRun passedAt(String sha) => RegressionRun(target: 'pre-merge', sha: sha, url: 'u',
        suites: ['a_test.dart'], startedAt: clock.now())
      ..record(SuiteResult('a_test.dart', passed: true, durationMs: 1));

    test('a pass at an older commit still counts when only specs/docs changed since', () async {
      save(state()
        ..stage = Stage.pr
        ..regression = passedAt('old'));
      proc.on('git diff --name-only old sha1',
          const ProcResult(0, 'specs/022-x/PIPELINE.md\nspecs/022-x/findings/round-1.json\nREADME.md\n'));
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'pr', '--pr', '57']);
      expect(r.exitCode, 0, reason: '${r.output}\n${proc.lines.join('\n')}');
    });

    test('a pass at an older commit does not count when code changed since', () async {
      save(state()
        ..stage = Stage.pr
        ..regression = passedAt('old'));
      proc.on('git diff --name-only old sha1',
          const ProcResult(0, 'specs/022-x/PIPELINE.md\nsrc/FoodManager.Flutter/lib/main.dart\n'));
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'pr', '--pr', '57']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'tests-failing');
    });

    test('a pass at an older commit does not count', () async {
      save(state()
        ..stage = Stage.pr
        ..regression = (RegressionRun(target: 'pre-merge', sha: 'old', url: 'u',
            suites: ['a_test.dart'], startedAt: clock.now())
          ..record(SuiteResult('a_test.dart', passed: true, durationMs: 1))));
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'pr', '--pr', '57']);
      expect(r.exitCode, 2);
      expect(state().blocked!.reason, contains('sha1'));
    });
  });

  test('next moves a merged PR from stage pr to stage release, enabling dev-run', () async {
    save(state()
      ..stage = Stage.pr
      ..prNumber = 57
      ..forceState(RunState.waitingMerge));
    gh.prs[57] = PullRequest(57, 'MERGED', 'm1');

    final n = await ff(['next', '--issue', '42']);
    expect(n.exitCode, 0, reason: n.output);
    expect(n.json['action'], 'release');
    expect(state().stage, Stage.release, reason: 'next must persist the pr->release transition, not just advise it');
    expect(state().state, RunState.running);

    // Would previously fail with "dev-run is for a merged feature at the release stage".
    gh.runs['deploy-to-dev.yml'] = [devRun(42, 'm1')];
    final r = await ff(['dev-run', '--issue', '42']);
    expect(r.exitCode, 0, reason: r.output);
  });

  group('dev-run and release-check', () {
    setUp(() {
      save(state()
        ..stage = Stage.release
        ..prNumber = 57);
      gh.prs[57] = PullRequest(57, 'MERGED', 'm1');
    });

    test('ready: records the build and checks out its commit in the worktree', () async {
      gh.runs['deploy-to-dev.yml'] = [devRun(42, 'm1')];
      final r = await ff(['dev-run', '--issue', '42']);
      expect(r.exitCode, 0, reason: r.output);
      expect(r.json['state'], 'ready');
      expect(state().devRun!.build, 142);
      expect(state().devRun!.mergeSha, 'm1');
      expect(proc.calls.any((c) => c.line == 'git checkout -q --detach m1' && c.cwd == wt), isTrue);
    });

    test('a build already tested by another feature is reused', () async {
      gh.runs['deploy-to-dev.yml'] = [devRun(42, 'm1')];
      DevRuns(common, clock).record(build: 142, sha: 'm1', passed: true, suites: ['a'], issue: 41);
      final r = await ff(['dev-run', '--issue', '42']);
      expect(r.json['cached'], isTrue);
      expect(state().devRun!.result, 'pass');
    });

    test('Deploy to Dev failed → blocked with the run link', () async {
      gh.runs['deploy-to-dev.yml'] = [devRun(42, 'm1', conclusion: 'failure')];
      final r = await ff(['dev-run', '--issue', '42']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'dev-deploy-failed');
      expect(state().blocked!.nextAction, contains('actions/runs/9042'));
    });

    test('release-check hands off only a passed build, then stage-done release closes the issue', () async {
      gh.runs['deploy-to-dev.yml'] = [devRun(42, 'm1')];
      gh.merged.add(MergedPr(57, 'Per-store lists', '022-per-store-lists', DateTime.utc(2026, 10, 2), 'm1'));
      await ff(['dev-run', '--issue', '42']);
      final before = await ff(['release-check', '--issue', '42']);
      expect(before.json['ready'], isFalse);
      DevRuns(common, clock).record(build: 142, sha: 'm1', passed: true, suites: ['a'], issue: 42);
      final r = await ff(['release-check', '--issue', '42']);
      expect(r.json['ready'], isTrue, reason: r.output);
      expect(r.json['command'],
          'gh workflow run promote-to-prod.yml -f build_number=142 -f emulator_suites_passed=true');
      expect(proc.called('gh workflow run'), isFalse, reason: 'ff never runs Promote to Prod');
      final done = await ff(['stage-done', '--issue', '42', '--stage', 'release']);
      expect(done.exitCode, 0, reason: done.output);
      expect(gh.issues[42]!.open, isFalse);
      expect(gh.issues[42]!.labels, contains('factory:on-dev'));
    });

    test('stage-done release is refused before the handoff is ready', () async {
      final r = await ff(['stage-done', '--issue', '42', '--stage', 'release']);
      expect(r.exitCode, 2);
      expect(state().blocked!.code, 'not-ready-for-prod');
    });

    test('a docs-only merge finishes with nothing to release', () async {
      gh.runs['deploy-to-dev.yml'] = [devRun(41, 'older')];
      proc.on('git merge-base --is-ancestor m1 older', const ProcResult(1));
      proc.on('git diff --name-only m1^ m1', const ProcResult(0, 'README.md\n'));
      final r = await ff(['dev-run', '--issue', '42']);
      expect(r.json['state'], 'nothing-to-release');
      expect(state().devRun!.result, 'none');
      expect((await ff(['stage-done', '--issue', '42', '--stage', 'release'])).exitCode, 0);
    });
  });

  test('begin --fix starts the fix run for a main-regression issue', () async {
    gh.issues[77] = Issue(77, 'Regression on main: dev build 142 fails the device suites', 'details',
        {mainRegressionLabel}, true, 'tony', []);
    proc
      ..on('git ls-tree --name-only origin/main specs/', const ProcResult(0, 'specs/022-per-store-lists\n'))
      ..on('git ls-remote --heads origin', const ProcResult(0, ''))
      ..onRespond('git worktree add', (_, args) {
        Directory(args[4]).createSync(recursive: true);
        return const ProcResult(0);
      });
    final r = await ff(['begin', '--issue', '77', '--fix']);
    expect(r.exitCode, 0, reason: r.output);
    expect(r.json['kind'], 'fix');
    expect(r.json['stage'], 'code');
    expect(gh.issues[77]!.labels, contains(mainRegressionLabel), reason: 'stage labels never remove it');
  });

  test('begin --bug starts an approved bug run, and refuses one that is not approved', () async {
    gh.issues[91] = Issue(91, 'Account icon button does nothing', 'Tapping it does nothing.',
        {'bug', bugApprovedLabel}, true, 'tony', []);
    proc
      ..on('git ls-tree --name-only origin/main specs/', const ProcResult(0, 'specs/022-per-store-lists\n'))
      ..on('git ls-remote --heads origin', const ProcResult(0, ''))
      ..onRespond('git worktree add', (_, args) {
        Directory(args[4]).createSync(recursive: true);
        return const ProcResult(0);
      });
    final r = await ff(['begin', '--issue', '91', '--bug']);
    expect(r.exitCode, 0, reason: r.output);
    expect(r.json['kind'], 'bug');
    expect(r.json['stage'], 'code');

    gh.issues[92] = Issue(92, 'Unapproved bug', 'body', {'bug', bugTriagedLabel}, true, 'tony', []);
    final blocked = await ff(['begin', '--issue', '92', '--bug']);
    expect(blocked.exitCode, 1);
  });

  test('begin refuses --fix and --bug together', () async {
    final r = await ff(['begin', '--issue', '42', '--fix', '--bug']);
    expect(r.exitCode, 1);
  });

  test('status lists features, ideas, main health and the device lock', () async {
    gh.addIssue(50, 'Dark mode');
    await deviceReady();
    final r = await ff(['status']);
    expect(r.exitCode, 0, reason: r.output);
    expect((r.json['features'] as List).single, containsPair('issue', 42));
    expect((r.json['ideas'] as List).single, containsPair('issue', 50));
    expect(r.json['deviceLock'], startsWith('held by #42'));
    expect(r.json['mainRegression'], isNull);
  });

  test('unlock breaks the device lock and stops a local API left running', () async {
    await ff(['local-api', 'start', '--issue', '42']);
    await ff(['lock', 'acquire', '--kind', 'device', '--issue', '43']);
    final r = await ff(['unlock']);
    expect(r.exitCode, 0, reason: r.output);
    expect((r.json['broken'] as Map)['issue'], 43);
    expect(r.json['localApiStopped'], isTrue);
    expect((await ff(['lock', 'show', '--kind', 'device', '--issue', '0'])).json['holder'], isNull);
  });

  test('changed records backend and infra flags on the run', () async {
    proc
      ..on('git merge-base HEAD origin/main', const ProcResult(0, 'base1\n'))
      ..on('git diff --name-only base1 HEAD', const ProcResult(0, 'src/FoodManager.Api/A.cs\n'));
    final r = await ff(['changed', '--issue', '42']);
    expect(r.exitCode, 0, reason: r.output);
    expect(r.json['backendChanged'], isTrue);
    expect(r.json['infraChanged'], isFalse);
    expect(r.json['base'], 'base1');
    expect(state().backendChanged, isTrue);
  });
}
