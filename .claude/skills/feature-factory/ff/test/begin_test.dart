import 'dart:io';

import 'package:ff/begin.dart';
import 'package:ff/config.dart';
import 'package:ff/git.dart';
import 'package:ff/github.dart';
import 'package:ff/labels.dart';
import 'package:ff/process.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory root;
late String repo;

Issue issue(int n, String title) => Issue(n, title, '', {'factory:idea'}, true, 'tony', []);

FakeProcessRunner gitFake() => FakeProcessRunner()
  ..on('git fetch', const ProcResult(0))
  ..on('git ls-tree --name-only origin/main specs/',
      const ProcResult(0, 'specs/019-autonomous-bug-ops\nspecs/020-settings\nspecs/PROGRAM.md\n'))
  ..on('git ls-remote --heads origin', const ProcResult(0, 'a\trefs/heads/main\nb\trefs/heads/021-feature-factory\n'))
  ..onRespond('git worktree add', (_, args) {
    Directory(args[4]).createSync(recursive: true); // worktree add -b <branch> <path> <from>
    return const ProcResult(0);
  });

Future<BeginResult> go(FakeProcessRunner p, Issue i, {RunKind kind = RunKind.feature}) => beginRun(
      repoRoot: repo,
      config: FactoryConfig.parse(fullConfigYaml.replaceFirst('../food-manager.worktrees', '../app.worktrees')).config!,
      git: Git(p, repo),
      issue: i,
      repoUrl: 'https://github.com/o/r',
      clock: FakeClock(),
      kind: kind,
    );

void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('ff_begin_');
    repo = '${root.path}/app'.replaceAll(r'\', '/');
    Directory(repo).createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('slugify: kebab-case, at most 40 chars, cut on a word boundary', () {
    expect(slugify('Per-store lists!'), 'per-store-lists');
    expect(slugify('  Hide   struck_through items (toggle) '), 'hide-struck-through-items-toggle');
    final long = slugify('Reorder categories to match the walking route of my usual supermarket');
    expect(long.length, lessThanOrEqualTo(40));
    expect(long, 'reorder-categories-to-match-the-walking');
  });

  test('next number is one past the highest spec folder or remote branch', () {
    expect(nextSpecNumber(['specs/019-a', 'specs/020-b', 'specs/PROGRAM.md'], ['main', '021-x', 'fix/y']), 22);
    expect(nextSpecNumber([], []), 1);
  });

  test('fix branches count too', () {
    expect(nextSpecNumber(['specs/020-b'], ['fix/023-regression-on-main']), 24);
  });

  test('--fix: a fix run for a main-regression issue starts at code with the failure as its brief', () async {
    final p = gitFake();
    final i = Issue(77, 'Regression on main: dev build 142 fails the device suites',
        '### `integration_test/sync_test.dart`\n\n```text\nExpected: 3\n```', {'factory:main-regression'}, true,
        'tony', []);
    final r = await go(p, i, kind: RunKind.fix);
    final run = r.run;
    expect(run.kind, RunKind.fix);
    expect(run.stage, Stage.code);
    expect(run.branch, '022-regression-on-main-dev-build-142-fails');
    expect(run.branch, isNot(startsWith('fix/')), reason: 'kept on the 0NN- scheme so numbering stays unique');
    expect(p.called('git worktree add -b ${run.branch}'), isTrue);
    final fixMd = File('${run.worktree}/${run.specDir}/fix.md').readAsStringSync();
    expect(fixMd, contains('integration_test/sync_test.dart'));
    expect(fixMd, contains('Expected: 3'));
    expect(fixMd, contains('#77'));
  });

  test('--fix refuses an issue that is not a main-regression issue', () async {
    expect(() => go(gitFake(), issue(42, 'Per-store lists'), kind: RunKind.fix), throwsA(isA<ArgumentError>()));
  });

  test('--bug: an approved bug run starts at code, brief has the issue body and the triage comment', () async {
    final p = gitFake();
    final triageComment = IssueComment(5, 'https://github.com/o/r/issues/42#issuecomment-5', 'claude',
        '$bugTriageMarker\n### Root cause\n`lib/pages/lists_home_page.dart:584` — plain `Container`, no `onTap`.',
        DateTime.utc(2026, 10, 3));
    final i = Issue(42, 'Account icon button in My Lists header does nothing', 'Tapping it does nothing.',
        {'bug', bugApprovedLabel}, true, 'tony', [triageComment]);
    final r = await go(p, i, kind: RunKind.bug);
    final run = r.run;
    expect(run.kind, RunKind.bug);
    expect(run.stage, Stage.code);
    expect(p.called('git worktree add -b ${run.branch}'), isTrue);
    final fixMd = File('${run.worktree}/${run.specDir}/fix.md').readAsStringSync();
    expect(fixMd, contains('Tapping it does nothing.'));
    expect(fixMd, contains('lib/pages/lists_home_page.dart:584'));
    expect(fixMd, contains('#42'));
  });

  test('--bug refuses an issue not labelled factory:bug-approved', () async {
    expect(() => go(gitFake(), issue(42, 'Per-store lists'), kind: RunKind.bug), throwsA(isA<ArgumentError>()));
  });

  test('--bug with no triage comment falls back to the issue body alone, not a crash', () async {
    final p = gitFake();
    final i = Issue(42, 'Per-store lists', 'the body', {bugApprovedLabel}, true, 'tony', []);
    final fixMd = File('${(await go(p, i, kind: RunKind.bug)).run.worktree}/specs/022-per-store-lists/fix.md')
        .readAsStringSync();
    expect(fixMd, contains('the body'));
    expect(fixMd, contains('no bug-triage comment found'));
  });

  test('creates worktree, branch, spec folder, state and log', () async {
    final p = gitFake();
    final r = await go(p, issue(42, 'Per-store lists'));
    expect(r.created, isTrue);
    final run = r.run;
    expect(run.branch, '022-per-store-lists');
    expect(run.specDir, 'specs/022-per-store-lists');
    expect(run.worktree, '${root.path.replaceAll(r'\', '/')}/app.worktrees/022-per-store-lists');
    expect(run.stage, Stage.research);
    expect(run.state, RunState.running);
    expect(run.timeline.single.kind, 'started');
    expect(p.called('git worktree add -b 022-per-store-lists ${run.worktree} origin/main'), isTrue);
    expect(p.calls.firstWhere((c) => c.line.startsWith('git fetch')).cwd, repo);
    final dir = '${run.worktree}/${run.specDir}';
    expect(RunStateStore.load(dir)!.issue, 42);
    expect(File('$dir/PIPELINE.md').readAsStringSync(), contains('# Pipeline — #42 Per-store lists'));
  });

  test('running begin again for the same issue reuses the run and creates nothing', () async {
    final p = gitFake();
    final first = await go(p, issue(42, 'Per-store lists'));
    final p2 = gitFake();
    final again = await go(p2, issue(42, 'Per-store lists'));
    expect(again.created, isFalse);
    expect(again.run.branch, first.run.branch);
    expect(p2.called('git worktree add'), isFalse);
  });

  test('copies device.local_files from the main checkout into the new worktree', () async {
    final yaml = fullConfigYaml
        .replaceFirst('../food-manager.worktrees', '../app.worktrees')
        .replaceFirst('required_when_changed:', 'local_files:\n    - android/app/src/dev/google-services.json\n'
            '    - android/app/src/prod/google-services.json\n  required_when_changed:');
    final config = FactoryConfig.parse(yaml).config!;
    // Present in the main checkout (like a maintainer-supplied, gitignored Firebase config)...
    final present = File('$repo/android/app/src/dev/google-services.json');
    present.parent.createSync(recursive: true);
    present.writeAsStringSync('{"real": "config"}');
    // ...but prod's copy was never placed on this machine.
    final r = await beginRun(
      repoRoot: repo,
      config: config,
      git: Git(gitFake(), repo),
      issue: issue(42, 'Per-store lists'),
      repoUrl: 'https://github.com/o/r',
      clock: FakeClock(),
    );
    final copied = File('${r.run.worktree}/android/app/src/dev/google-services.json');
    expect(copied.existsSync(), isTrue, reason: 'worktree add never copies gitignored/untracked files on its own');
    expect(copied.readAsStringSync(), '{"real": "config"}');
    expect(File('${r.run.worktree}/android/app/src/prod/google-services.json').existsSync(), isFalse,
        reason: 'nothing to copy when the main checkout does not have it either — not this function\'s job to invent one');
  });

  test('findRun locates a run by issue across worktrees', () async {
    await go(gitFake(), issue(42, 'Per-store lists'));
    final config = FactoryConfig.parse(fullConfigYaml.replaceFirst('../food-manager.worktrees', '../app.worktrees')).config!;
    expect(findRun(repo, config, 42)!.branch, '022-per-store-lists');
    expect(findRun(repo, config, 43), isNull);
    expect(allRuns(repo, config).map((r) => r.issue), [42]);
  });
}
