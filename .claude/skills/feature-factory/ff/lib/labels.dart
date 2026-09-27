import 'run_state.dart';

const blockedLabel = 'factory:blocked';

class LabelDiff {
  final List<String> add;
  final List<String> remove;
  const LabelDiff(this.add, this.remove);
  bool get isEmpty => add.isEmpty && remove.isEmpty;
  Map<String, Object?> toJson() => {'add': add, 'remove': remove};
}

/// The label for the last *completed* stage (FR-005). A blocked run keeps
/// the label it had while running; `factory:blocked` is added alongside.
String stageLabel(FeatureRun run) {
  switch (run.state) {
    case RunState.released:
      return 'factory:released';
    case RunState.dropped:
      return 'factory:dropped';
    default:
  }
  final atGate = run.state == RunState.waitingGate;
  switch (run.stage) {
    case Stage.research:
      return atGate ? 'factory:research-done' : 'factory:idea';
    case Stage.spec:
      return 'factory:research-done';
    case Stage.code:
      final started = run.timeline.any((e) => e.stage == Stage.code && e.kind == 'started');
      return started ? 'factory:in-build' : 'factory:spec-approved';
    case Stage.verify:
    case Stage.review:
    case Stage.fix:
      return 'factory:in-build';
    case Stage.pr:
      return run.state == RunState.waitingMerge ? 'factory:ready-to-merge' : 'factory:in-build';
    case Stage.release:
      return 'factory:ready-to-merge';
  }
}

/// Minimal label changes to bring [current] in line with [run].
LabelDiff labelsFor(FeatureRun run, Set<String> current) {
  final want = {stageLabel(run), if (run.state == RunState.blocked) blockedLabel};
  final have = current.where((l) => l.startsWith('factory:')).toSet();
  return LabelDiff(
    [for (final l in want) if (!have.contains(l)) l],
    [for (final l in have) if (!want.contains(l)) l],
  );
}

class FactoryLabel {
  final String name;
  final String color;
  final String description;
  const FactoryLabel(this.name, this.color, this.description);
}

/// The label set from contracts/github-surface.md.
const factoryLabels = [
  FactoryLabel('factory:idea', 'c5def5', 'New idea, not yet researched'),
  FactoryLabel('factory:research-done', 'bfd4f2', 'Research brief posted — waiting for /go, /revise or /drop'),
  FactoryLabel('factory:spec-approved', '0e8a16', 'Spec approved at Gate 2'),
  FactoryLabel('factory:in-build', 'fbca04', 'Code, tests and reviews in progress'),
  FactoryLabel('factory:ready-to-merge', '1d76db', 'PR open — merge it to release'),
  FactoryLabel('factory:released', '5319e7', 'Released to the Play internal track'),
  FactoryLabel('factory:blocked', 'd93f0b', 'Stopped — see the Pipeline status comment'),
  FactoryLabel('factory:dropped', 'cccccc', 'Dropped by the maintainer'),
];
