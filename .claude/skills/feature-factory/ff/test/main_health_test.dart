import 'dart:io';

import 'package:ff/dev_runs.dart';
import 'package:ff/labels.dart';
import 'package:ff/main_health.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_github.dart';

late FakeGitHub gh;
MainHealth health() => MainHealth(gh);

final failure = SuiteResult('integration_test/sync_test.dart', passed: false, durationMs: 1, failure: 'Expected: 3');

void main() {
  setUp(() => gh = FakeGitHub());

  test('healthy when no open issue carries factory:main-regression', () async {
    gh.addIssue(5, 'Unrelated', labels: {'bug'});
    expect(await health().get(), isNull);
  });

  test('set opens one issue with the build, commit, failing suites and the cause', () async {
    final n = await health().set(build: 142, sha: 'abc1234def', failed: [failure], runUrl: 'https://run/9', foundBy: 42);
    final i = gh.issues[n]!;
    expect(i.labels, {mainRegressionLabel});
    expect(i.title, 'Regression on main: dev build 142 fails the device suites');
    expect(i.body, contains('integration_test/sync_test.dart'));
    expect(i.body, contains('Expected: 3'));
    expect(i.body, contains('abc1234'));
    expect(i.body, contains('#42'));
    expect((await health().get())!.number, n);
  });

  test('set while already failing updates the same issue instead of opening another', () async {
    final first = await health().set(build: 142, sha: 'a', failed: [failure], runUrl: 'u', foundBy: 42);
    final again = await health().set(build: 143, sha: 'b', failed: [failure], runUrl: 'u', foundBy: 43);
    expect(again, first);
    expect(gh.writes.where((w) => w.startsWith('issue:')), hasLength(1));
    expect(gh.marked(first, 'main-health').single.body, contains('build 143'));
  });

  test('clear closes it, saying which build passed; clearing when healthy does nothing', () async {
    final n = await health().set(build: 142, sha: 'a', failed: [failure], runUrl: 'u', foundBy: 42);
    expect(await health().clear(build: 144, sha: 'c'), n);
    expect(gh.issues[n]!.open, isFalse);
    expect(gh.marked(n, 'main-health').single.body, contains('build 144 passes'));
    expect(await health().get(), isNull);
    expect(await health().clear(build: 145, sha: 'd'), isNull);
  });

  group('dev runs store', () {
    late Directory common;
    setUp(() => common = Directory.systemTemp.createTempSync('ff_devruns_'));
    tearDown(() => common.deleteSync(recursive: true));
    DevRuns store() => DevRuns(common.path, FakeClock());

    test('remembers a build result so other features reuse it', () {
      store().record(build: 142, sha: 'abc', passed: true, suites: ['a_test.dart', 'b_test.dart'], issue: 42);
      final r = store().forBuild(142)!;
      expect(r.passed, isTrue);
      expect(r.sha, 'abc');
      expect(r.issue, 42);
      expect(store().forBuild(143), isNull);
    });

    test('a passing build moves each suite\'s last-passed-on-main commit; a failing one does not', () {
      store().record(build: 140, sha: 'old', passed: true, suites: ['a_test.dart'], issue: 1);
      store().record(build: 142, sha: 'new', passed: false, suites: ['a_test.dart'], issue: 2);
      expect(store().lastPassedOnMain('a_test.dart'), (sha: 'old', build: 140));
      store().record(build: 143, sha: 'newer', passed: true, suites: ['a_test.dart'], issue: 3);
      expect(store().lastPassedOnMain('a_test.dart'), (sha: 'newer', build: 143));
      expect(store().lastPassedOnMain('never_test.dart'), isNull);
    });
  });
}
