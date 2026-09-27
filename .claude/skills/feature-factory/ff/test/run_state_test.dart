import 'dart:convert';
import 'dart:io';

import 'package:ff/run_state.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 10, 1, 12);

FeatureRun sample() => FeatureRun(
      issue: 42,
      slug: 'per-store-lists',
      specDir: 'specs/022-per-store-lists',
      branch: '022-per-store-lists',
      worktree: 'C:/repos/food-manager.worktrees/022-per-store-lists',
    );

FeatureRun full() {
  final r = sample()
    ..statusCommentId = 111
    ..prNumber = 57
    ..backendChanged = true
    ..gates.add(GateDecision(
        gate: 1, command: 'go', notes: 'focus offline', author: 'tony',
        commentUrl: 'https://x/c/9', commentId: 9, at: t0))
    ..fixLoop.round = 1
    ..fixLoop.findings.add(Finding(
        fingerprint: 'abc', source: 'ux', severity: 'high', summary: 'No label',
        file: 'lib/a.dart', triage: 'fix-now', triageReason: 'real', seenInRounds: [1]))
    ..release = Release(bump: 'patch', batchedIssues: [43], prodDeploy: 'awaiting', mainSha: 'deadbeef')
    ..addEvent(Event(at: t0, stage: Stage.research, kind: 'started', text: 'go', details: 'x'));
  r.block(Blocked(code: 'stall', reason: 'r', nextAction: 'n', detailRef: '#round-1', since: t0));
  return r;
}

void main() {
  test('new run starts at research, running, schema 1', () {
    final r = sample();
    expect(r.stage, Stage.research);
    expect(r.state, RunState.running);
    expect(r.toJson()['schema'], 1);
    expect(r.toJson()['state'], 'running');
  });

  test('JSON round-trip keeps every field', () {
    final json = jsonDecode(jsonEncode(full().toJson())) as Map<String, dynamic>;
    final back = FeatureRun.fromJson(json);
    expect(jsonEncode(back.toJson()), jsonEncode(full().toJson()));
    expect(back.blocked!.code, 'stall');
    expect(back.state, RunState.blocked);
    expect(back.fixLoop.findings.single.seenInRounds, [1]);
    expect(back.release!.batchedIssues, [43]);
  });

  test('states use kebab-case names in JSON', () {
    final r = sample()..transition(RunState.waitingGate);
    expect(r.toJson()['state'], 'waiting-gate');
  });

  group('transitions', () {
    const allowed = {
      RunState.running: {RunState.running, RunState.waitingGate, RunState.waitingMerge, RunState.blocked, RunState.released},
      RunState.waitingGate: {RunState.running, RunState.dropped},
      RunState.waitingMerge: {RunState.running, RunState.dropped},
      RunState.blocked: {RunState.running, RunState.dropped},
      RunState.released: <RunState>{},
      RunState.dropped: <RunState>{},
    };
    for (final from in RunState.values) {
      for (final to in RunState.values) {
        final ok = allowed[from]!.contains(to);
        test('${from.name} -> ${to.name} ${ok ? 'allowed' : 'refused'}', () {
          final r = sample()..forceState(from);
          if (ok) {
            r.transition(to);
            expect(r.state, to);
          } else {
            expect(() => r.transition(to), throwsA(isA<InvalidTransition>()));
          }
        });
      }
    }
  });

  test('block sets blocked details; unblock clears them and returns to running', () {
    final r = sample()
      ..block(Blocked(code: 'lock-held', reason: 'r', nextAction: 'n', since: t0));
    expect(r.state, RunState.blocked);
    r.unblock();
    expect(r.state, RunState.running);
    expect(r.blocked, isNull);
  });

  test('timeline is append-only', () {
    final r = sample()..addEvent(Event(at: t0, stage: Stage.research, kind: 'step', text: 'a'));
    expect(() => r.timeline.clear(), throwsUnsupportedError);
    expect(r.timeline, hasLength(1));
  });

  test('store saves and loads PIPELINE.state.json', () {
    final dir = Directory.systemTemp.createTempSync('ff_state_');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(RunStateStore.load(dir.path), isNull);
    RunStateStore.save(dir.path, full());
    expect(File('${dir.path}/PIPELINE.state.json').existsSync(), isTrue);
    expect(RunStateStore.load(dir.path)!.issue, 42);
  });
}
