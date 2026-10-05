import 'dart:convert';
import 'dart:io';

import 'package:ff/begin.dart';
import 'package:ff/flaky.dart';
import 'package:ff/github.dart';
import 'package:ff/labels.dart';
import 'package:ff/run_state.dart';
import 'package:ff/stage_commands.dart';
import 'package:test/test.dart';

import 'fakes/fake_github.dart';

late Directory dir;

FeatureRun bugRun({Stage stage = Stage.code}) => FeatureRun(
    issue: 62, slug: 's', specDir: 'specs/030-s', branch: '030-s', worktree: dir.path, kind: RunKind.bug, stage: stage);

Issue approved(int n) => Issue(n, 'bug $n', 'body $n', {bugApprovedLabel}, true, 'tony', []);

void main() {
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ff_batch_');
    Directory('${dir.path}/specs/030-s').createSync(recursive: true);
    File('${dir.path}/specs/030-s/fix.md').writeAsStringSync('# Bug: first\n');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('addToBatch', () {
    test('adds the bug and appends its brief to fix.md', () {
      final run = bugRun();
      addToBatch(run: run, issue: approved(64), runs: [run]);
      expect(run.allIssues, [62, 64]);
      expect(File('${dir.path}/specs/030-s/fix.md').readAsStringSync(), contains('# Bug: bug 64'));
    });

    test('refuses an unapproved issue, one already owned, a non-bug run and a run past code', () {
      final run = bugRun();
      expect(() => addToBatch(run: run, issue: Issue(64, 't', '', {}, true, 'a', []), runs: [run]),
          throwsArgumentError);
      expect(() => addToBatch(run: run, issue: approved(62), runs: [run]), throwsArgumentError);
      final feature = FeatureRun(issue: 9, slug: 's', specDir: 'specs/030-s', branch: 'b', worktree: dir.path);
      expect(() => addToBatch(run: feature, issue: approved(64), runs: [feature]), throwsArgumentError);
      final late = bugRun(stage: Stage.verify);
      expect(() => addToBatch(run: late, issue: approved(64), runs: [late]), throwsArgumentError);
    });
  });

  test('batchQueue lists approved bugs no run owns, in issue order', () async {
    final gh = FakeGitHub()
      ..addIssue(66, 'c', labels: {bugApprovedLabel})
      ..addIssue(64, 'b', labels: {bugApprovedLabel})
      ..addIssue(62, 'a', labels: {bugApprovedLabel})
      ..addIssue(70, 'triaged only', labels: {bugTriagedLabel});
    final run = bugRun()..batch.add(64);
    final q = await batchQueue(gh: gh, runs: [run]);
    expect([for (final i in q) i.number], [66]);
  });

  test('a run round-trips its batch and exposes every issue', () {
    final run = bugRun()..batch.addAll([64, 66]);
    final back = FeatureRun.fromJson(jsonDecode(jsonEncode(run.toJson())) as Map);
    expect(back.batch, [64, 66]);
    expect(back.allIssues, [62, 64, 66]);
  });

  group('labels', () {
    test('merged while releasing, on-dev once passed, and prod\'s released label is never stripped', () {
      expect(stageLabel(bugRun(stage: Stage.release)), mergedLabel);
      final done = bugRun(stage: Stage.release)..forceState(RunState.released);
      expect(stageLabel(done), onDevLabel);
      expect(labelsFor(done, {onDevLabel, releasedLabel}).remove, isEmpty);
    });
  });

  group('withFixesLines', () {
    test('adds a Fixes line for each issue the body does not already close', () {
      expect(withFixesLines('Summary\n\nFixes #62', [62, 64]), 'Summary\n\nFixes #62\n\nFixes #64\n');
      expect(withFixesLines('closes #7', [7]), 'closes #7');
    });
  });

  group('reportFlaky', () {
    test('files one issue per test, then adds occurrences to it', () async {
      final gh = FakeGitHub();
      final first = await reportFlaky(gh: gh, suite: 'sync_test', test: 'pulls', details: 'run 1');
      expect(first.created, isTrue);
      expect(gh.issues[first.issue]!.labels, contains(flakyTestLabel));
      final again = await reportFlaky(gh: gh, suite: 'sync_test', test: 'pulls', details: 'run 2');
      final third = await reportFlaky(gh: gh, suite: 'sync_test', test: 'pulls', details: 'run 3');
      expect([again.created, again.issue, again.occurrences], [false, first.issue, 2]);
      expect(third.occurrences, 3);
      final other = await reportFlaky(gh: gh, suite: 'sync_test', test: 'pushes', details: 'x');
      expect(other.issue, isNot(first.issue));
    });
  });
}
