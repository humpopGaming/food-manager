import 'package:ff/labels.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 10, 1);

FeatureRun at(Stage s, RunState st, {bool codeStarted = false}) {
  final r = FeatureRun(issue: 1, slug: 's', specDir: 'd', branch: 'b', worktree: 'w', stage: s)
    ..forceState(st);
  if (codeStarted) r.addEvent(Event(at: t0, stage: Stage.code, kind: 'started', text: ''));
  return r;
}

void main() {
  test('setup knows every label a run can be given', () {
    expect(factoryLabels.map((l) => l.name), containsAll([mergedLabel, onDevLabel, releasedLabel]));
  });

  test('thirteen labels with colours, including main-regression and the bug-triage pair', () {
    expect(factoryLabels, hasLength(13));
    expect(factoryLabels.every((l) => l.name.startsWith('factory:') && l.color.length == 6), isTrue);
    expect(factoryLabels.map((l) => l.name), contains(mainRegressionLabel));
    expect(factoryLabels.map((l) => l.name), containsAll([bugTriagedLabel, bugApprovedLabel]));
  });

  test('stage moves never add or remove factory:main-regression', () {
    final d = labelsFor(at(Stage.code, RunState.running, codeStarted: true),
        {'factory:spec-approved', mainRegressionLabel});
    expect(d.add, ['factory:in-build']);
    expect(d.remove, ['factory:spec-approved']);
    final none = labelsFor(at(Stage.code, RunState.running, codeStarted: true), {'factory:in-build'});
    expect(none.add, isNot(contains(mainRegressionLabel)));
  });

  group('stage label (last completed stage)', () {
    final cases = <String, (FeatureRun, String)>{
      'research running': (at(Stage.research, RunState.running), 'factory:idea'),
      'research at gate': (at(Stage.research, RunState.waitingGate), 'factory:research-done'),
      'spec running': (at(Stage.spec, RunState.running), 'factory:research-done'),
      'spec at gate': (at(Stage.spec, RunState.waitingGate), 'factory:research-done'),
      'code approved, not started': (at(Stage.code, RunState.running), 'factory:spec-approved'),
      'code started': (at(Stage.code, RunState.running, codeStarted: true), 'factory:in-build'),
      'review': (at(Stage.review, RunState.running, codeStarted: true), 'factory:in-build'),
      'pr open, waiting merge': (at(Stage.pr, RunState.waitingMerge), 'factory:ready-to-merge'),
      'release running': (at(Stage.release, RunState.running), 'factory:merged'),
      'released (passed on dev)': (at(Stage.release, RunState.released), 'factory:on-dev'),
      'dropped': (at(Stage.spec, RunState.dropped), 'factory:dropped'),
    };
    cases.forEach((name, c) {
      test(name, () => expect(stageLabel(c.$1), c.$2));
    });
  });

  test('moving on sets the new label and removes the old one only', () {
    final d = labelsFor(at(Stage.research, RunState.waitingGate), {'factory:idea', 'enhancement'});
    expect(d.add, ['factory:research-done']);
    expect(d.remove, ['factory:idea']);
  });

  test('blocked keeps the stage label and adds factory:blocked', () {
    final d = labelsFor(at(Stage.review, RunState.blocked, codeStarted: true), {'factory:in-build'});
    expect(d.add, ['factory:blocked']);
    expect(d.remove, isEmpty);
  });

  test('unblocked removes factory:blocked', () {
    final d = labelsFor(at(Stage.review, RunState.running, codeStarted: true),
        {'factory:in-build', 'factory:blocked'});
    expect(d.add, isEmpty);
    expect(d.remove, ['factory:blocked']);
  });

  test('no change when labels already right', () {
    final d = labelsFor(at(Stage.research, RunState.running), {'factory:idea'});
    expect(d.isEmpty, isTrue);
  });
}
