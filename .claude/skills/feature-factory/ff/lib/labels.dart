import 'run_state.dart';

const blockedLabel = 'factory:blocked';

/// Set only by `main-health` on the issue tracking a failed post-merge dev run
/// (research R18); stage moves never touch it.
const mainRegressionLabel = 'factory:main-regression';

/// Pre-run labels for a `RunKind.bug` issue (bug-triage skill / design.md
/// "fix pipeline"). Neither is touched by `ff` stage moves: `bug-triage`
/// applies `bugTriagedLabel` after posting its findings comment; the
/// maintainer swaps it for `bugApprovedLabel` by hand (the Gate-1-equivalent
/// decision, made via label instead of a `/go` comment) once they're happy
/// with the triage. `ff begin --bug` requires `bugApprovedLabel` and, once
/// the run exists, hands labeling back to the normal `stageLabel`/`labelsFor`
/// machinery below (`factory:in-build` etc.), same as a feature run.
const bugTriagedLabel = 'factory:bug-triaged';
const bugApprovedLabel = 'factory:bug-approved';

/// Deployment state of a merged change. The issue itself closes on merge (the PR's
/// `Fixes #N`); these labels say how far the fix has travelled: `mergedLabel` as soon as the
/// PR merges, `onDevLabel` once the full device suite passed on the dev build, and
/// `releasedLabel` once Promote to Prod shipped it (set by that workflow, never by `ff`).
const mergedLabel = 'factory:merged';
const onDevLabel = 'factory:on-dev';
const releasedLabel = 'factory:released';

/// An intermittently failing test, one issue per test (`ff flaky`).
const flakyTestLabel = 'flaky-test';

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
      return onDevLabel;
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
      return mergedLabel;
  }
}

/// Minimal label changes to bring [current] in line with [run].
LabelDiff labelsFor(FeatureRun run, Set<String> current) {
  final want = {stageLabel(run), if (run.state == RunState.blocked) blockedLabel};
  final have = current
      .where((l) => l.startsWith('factory:') && l != mainRegressionLabel && l != releasedLabel)
      .toSet();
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
  FactoryLabel('factory:ready-to-merge', '1d76db', 'PR open, full regression suite green — merge it'),
  FactoryLabel(mergedLabel, '5319e7', 'Merged to main, waiting for the dev re-test'),
  FactoryLabel(onDevLabel, '1d76db', 'Passed the full device suite on dev, ready for Promote to Prod'),
  FactoryLabel(releasedLabel, '0e8a16', 'Shipped to prod by Promote to Prod'),
  FactoryLabel('factory:blocked', 'd93f0b', 'Stopped — see the Pipeline status comment'),
  FactoryLabel('factory:dropped', 'cccccc', 'Dropped by the maintainer'),
  FactoryLabel(mainRegressionLabel, 'b60205', 'main fails the regression suite on dev — features held at Gate 3'),
  FactoryLabel(bugTriagedLabel, 'd4c5f9', 'Bug investigated, findings posted — waiting for the maintainer to approve'),
  FactoryLabel(bugApprovedLabel, '0e8a16', 'Maintainer approved the triage — ready for ff begin --bug'),
];
