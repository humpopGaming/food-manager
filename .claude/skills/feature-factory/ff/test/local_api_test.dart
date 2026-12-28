import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/local_api.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory common;
late FakeClock clock;
late FakeProcessRunner proc;

/// Health answers: the first [downFor] probes fail, then it is up.
late int probes;
int downFor = 0;
bool upBeforeStart = false;

FactoryConfig config([String yaml = fullConfigYaml]) => FactoryConfig.parse(yaml).config!;

LocalApi api([FactoryConfig? c]) => LocalApi(
      commonDir: common.path,
      config: c ?? config(),
      proc: proc,
      clock: clock,
      probe: (url) async {
        probes++;
        if (proc.started.isEmpty) return upBeforeStart;
        return probes > downFor;
      },
      delay: (d) async => clock.advance(d),
    );

void main() {
  setUp(() {
    common = Directory.systemTemp.createTempSync('ff_api_');
    clock = FakeClock();
    proc = FakeProcessRunner();
    probes = 0;
    downFor = 0;
    upBeforeStart = false;
  });
  tearDown(() => common.deleteSync(recursive: true));

  test('start runs local_api.start in the feature worktree and waits for health', () async {
    downFor = 3;
    final r = await api().start(issue: 42, worktree: 'C:/wt/022-x', sha: 'sha1');
    expect(r.ok, isTrue, reason: r.problem);
    expect(proc.started.values.single, 'dotnet run --project src/FoodManager.Api -- --environment Development');
    expect(proc.startedCwd.values.single, 'C:/wt/022-x');
    expect(r.url, 'https://10.0.2.2:5001');
    expect(api().status()!.issue, 42);
    expect(File('${common.path}/feature-factory/local-api.json').existsSync(), isTrue);
  });

  test('never healthy before the timeout → stopped, with the end of its log', () async {
    downFor = 1 << 30;
    File('${common.path}/feature-factory/local-api.log').createSync(recursive: true);
    final a = api();
    final pending = a.start(issue: 42, worktree: 'w', sha: 'sha1');
    final r = await pending;
    expect(r.ok, isFalse);
    expect(r.code, 'local-api-failed');
    expect(r.problem, contains('did not answer https://localhost:5001/health within 180 s'));
    expect(proc.killed, [proc.started.keys.single]);
    expect(a.status(), isNull);
  });

  test('the log excerpt is the last 40 lines of what the API printed', () async {
    downFor = 1 << 30;
    final a = api();
    final r = await a.start(issue: 42, worktree: 'w', sha: 'sha1', onStarted: () {
      File(a.logFile).writeAsStringSync(List.generate(60, (i) => 'log $i').join('\n'));
    });
    expect(r.details!.split('\n'), hasLength(40));
    expect(r.details, endsWith('log 59'));
  });

  test('something else already answering on the port → refused, nothing started', () async {
    upBeforeStart = true;
    final r = await api().start(issue: 42, worktree: 'w', sha: 'sha1');
    expect(r.ok, isFalse);
    expect(r.code, 'local-api-port-busy');
    expect(r.next, contains('stop the API'));
    expect(proc.started, isEmpty);
  });

  test('already running for this feature → reused, not started twice', () async {
    await api().start(issue: 42, worktree: 'w', sha: 'sha1');
    final again = await api().start(issue: 42, worktree: 'w', sha: 'sha1');
    expect(again.ok, isTrue);
    expect(again.reused, isTrue);
    expect(proc.started, hasLength(1));
  });

  test('left running from an earlier commit of the same worktree → restarted, never reused', () async {
    await api().start(issue: 42, worktree: 'w', sha: 'old');
    final again = await api().start(issue: 42, worktree: 'w', sha: 'new');
    expect(again.reused, isFalse);
    expect(proc.started, hasLength(2));
    expect(api().status()!.sha, 'new');
  });

  test('left running by another feature → stopped first, then started here', () async {
    await api().start(issue: 41, worktree: 'w41', sha: 'sha1');
    final first = proc.started.keys.single;
    await api().start(issue: 42, worktree: 'w42', sha: 'sha1');
    expect(proc.killed, [first]);
    expect(api().status()!.issue, 42);
  });

  test('stop kills it and forgets it; stopping twice is fine', () async {
    await api().start(issue: 42, worktree: 'w', sha: 'sha1');
    expect(await api().stop(), isTrue);
    expect(proc.killed, hasLength(1));
    expect(api().status(), isNull);
    expect(await api().stop(), isFalse);
  });
}
