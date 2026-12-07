import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/dev_runs.dart';
import 'package:ff/git.dart';
import 'package:ff/github.dart';
import 'package:ff/process.dart';
import 'package:ff/release.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_github.dart';
import 'fakes/fake_process.dart';
import 'fixtures.dart';

late FakeGitHub gh;
late FakeProcessRunner proc;
late Directory common;
FactoryConfig get config => FactoryConfig.parse(fullConfigYaml).config!;
Git git() => Git(proc, '/wt');

WorkflowRun run(int number, String sha, {String status = 'completed', String conclusion = 'success'}) =>
    WorkflowRun(9000 + number, number, status, conclusion, sha, 'https://github.com/o/r/actions/runs/${9000 + number}');

/// `ancestors[a]` = commits that contain a.
Map<String, Set<String>> ancestors = {};

void main() {
  setUp(() {
    gh = FakeGitHub();
    common = Directory.systemTemp.createTempSync('ff_rel_');
    ancestors = {};
    proc = FakeProcessRunner()
      ..on('git fetch', const ProcResult(0))
      ..onRespond('git merge-base --is-ancestor', (_, args) {
        final (a, b) = (args[2], args[3]);
        return ProcResult(a == b || (ancestors[a]?.contains(b) ?? false) ? 0 : 1);
      });
  });
  tearDown(() => common.deleteSync(recursive: true));

  group('dev run for a merge', () {
    Future<DevRunStatus> check(String mergeSha) =>
        checkDevRun(gh: gh, git: git(), config: config, mergeSha: mergeSha);

    test('latest Deploy to Dev is the merge commit and passed → ready with build = offset + run number', () async {
      gh.runs['deploy-to-dev.yml'] = [run(42, 'm1')];
      final s = await check('m1');
      expect(s.state, 'ready');
      expect(s.build, 142);
      expect(s.sha, 'm1');
      expect(s.runUrl, 'https://github.com/o/r/actions/runs/9042');
    });

    test('a build number multiplier applies to (offset + run number)', () async {
      gh.runs['deploy-to-dev.yml'] = [run(42, 'm1')];
      final scaled = FactoryConfig.parse(fullConfigYaml.replaceFirst(
          'build_number_offset: 100', 'build_number_offset: 100\n  build_number_multiplier: 10')).config!;
      final s = await checkDevRun(gh: gh, git: git(), config: scaled, mergeSha: 'm1');
      expect(s.build, 1420);
    });

    test('a later build that contains the merge is used instead', () async {
      ancestors['m1'] = {'m2'};
      gh.runs['deploy-to-dev.yml'] = [run(43, 'm2')];
      final s = await check('m1');
      expect(s.state, 'ready');
      expect(s.build, 143);
      expect(s.sha, 'm2');
    });

    test('still running → watch, naming the run', () async {
      gh.runs['deploy-to-dev.yml'] = [run(42, 'm1', status: 'in_progress', conclusion: '')];
      final s = await check('m1');
      expect(s.state, 'watch');
      expect(s.runId, 9042);
    });

    test('failed → failed with the link', () async {
      gh.runs['deploy-to-dev.yml'] = [run(42, 'm1', conclusion: 'failure')];
      final s = await check('m1');
      expect(s.state, 'failed');
      expect(s.reason, contains('Deploy to Dev failed for build 142'));
      expect(s.runUrl, contains('9042'));
    });

    test('not started yet for a code change → waiting', () async {
      gh.runs['deploy-to-dev.yml'] = [run(41, 'older')];
      proc.on('git diff --name-only m1^ m1', const ProcResult(0, 'src/a.dart\n'));
      final s = await check('m1');
      expect(s.state, 'waiting');
      expect(s.reason, contains('has not started'));
    });

    test('a docs-only merge makes no dev build → nothing to release', () async {
      gh.runs['deploy-to-dev.yml'] = [run(41, 'older')];
      proc.on('git diff --name-only m1^ m1', const ProcResult(0, 'specs/022-x/spec.md\nREADME.md\n'));
      final s = await check('m1');
      expect(s.state, 'nothing-to-release');
    });
  });

  group('Promote to Prod handoff', () {
    DevRuns store() => DevRuns(common.path, FakeClock());

    Future<Handoff> check(int build, String sha) =>
        checkHandoff(gh: gh, git: git(), config: config, devRuns: store(), build: build, sha: sha);

    setUp(() {
      gh.runs['deploy-to-dev.yml'] = [run(42, 'm2')];
      gh.releaseList.add(ReleaseInfo('v0.2.0+140', DateTime.utc(2026, 10, 1)));
      proc.on('git fetch --tags', const ProcResult(0));
      proc.on('git rev-list -n 1 v0.2.0+140', const ProcResult(0, 'p140\n'));
      ancestors = {
        'p140': {'m1', 'm2'},
        'old': {'p140', 'm1', 'm2'},
        'm1': {'m2'},
      };
      gh.merged.addAll([
        MergedPr(60, 'Per-store lists', '022-per-store-lists', DateTime.utc(2026, 10, 2), 'm1'),
        MergedPr(61, 'Fix regression', 'fix/023-regression', DateTime.utc(2026, 10, 2, 1), 'm2'),
        MergedPr(55, 'Already in prod', '019-old', DateTime.utc(2026, 9, 30), 'old'),
      ]);
    });

    test('build passed and is what dev runs → ready, listing every PR since the last prod release', () async {
      store().record(build: 142, sha: 'm2', passed: true, suites: ['a'], issue: 42);
      final h = await check(142, 'm2');
      expect(h.ready, isTrue, reason: h.reason);
      expect(h.prs.map((p) => p.number), [60, 61]);
      expect(h.lastProdTag, 'v0.2.0+140');
      expect(h.command, 'gh workflow run promote-to-prod.yml -f build_number=142 -f emulator_suites_passed=true');
    });

    test('build not tested yet → not ready, and no command', () async {
      final h = await check(142, 'm2');
      expect(h.ready, isFalse);
      expect(h.reason, contains('build 142 has not been through the device suites'));
      expect(h.command, isNull);
    });

    test('build failed → not ready', () async {
      store().record(build: 142, sha: 'm2', passed: false, suites: ['a'], issue: 42);
      final h = await check(142, 'm2');
      expect(h.ready, isFalse);
      expect(h.reason, contains('failed'));
    });

    test('dev has moved on to a newer build → not ready, naming it', () async {
      store().record(build: 142, sha: 'm2', passed: true, suites: ['a'], issue: 42);
      gh.runs['deploy-to-dev.yml'] = [run(43, 'm3')];
      final h = await check(142, 'm2');
      expect(h.ready, isFalse);
      expect(h.reason, contains('dev is now on build 143'));
    });

    test('no prod release yet → every merged PR in the build is listed', () async {
      gh.releaseList.clear();
      store().record(build: 142, sha: 'm2', passed: true, suites: ['a'], issue: 42);
      final h = await check(142, 'm2');
      expect(h.prs.map((p) => p.number), [60, 61, 55]);
      expect(h.lastProdTag, isNull);
    });
  });
}
