import 'github.dart';
import 'locks.dart';
import 'pipeline_md.dart';
import 'run_io.dart';
import 'run_state.dart';

class FeatureStatus {
  final int issue;
  final String title;
  final String stage;
  final String state;
  final String why;
  final String next;
  final String log;
  FeatureStatus(this.issue, this.title, this.stage, this.state, this.why, this.next, this.log);

  Map<String, Object?> toJson() =>
      {'issue': issue, 'title': title, 'stage': stage, 'state': state, 'why': why, 'next': next, 'log': log};
}

class StatusReport {
  final IssueSummary? mainRegression;
  final String deviceLock;
  final int? localApiIssue;
  final List<FeatureStatus> features;
  final List<IssueSummary> ideas;
  StatusReport(this.mainRegression, this.deviceLock, this.localApiIssue, this.features, this.ideas);

  Map<String, Object?> toJson() => {
        'mainRegression': mainRegression == null
            ? null
            : {
                'issue': mainRegression!.number,
                'title': mainRegression!.title,
                'note': 'every feature is held at Gate 3 until #${mainRegression!.number} is fixed and dev passes again',
              },
        'deviceLock': deviceLock,
        'localApi': localApiIssue == null ? 'not running' : 'running for #$localApiIssue',
        'features': [...features.map((f) => f.toJson())],
        'ideas': [for (final i in ideas) {'issue': i.number, 'title': i.title, 'next': '/feature-factory ${i.number}'}],
      };
}

bool _held(FeatureRun r) =>
    r.kind != RunKind.fix &&
    (r.state == RunState.waitingMerge || (r.stage == Stage.release && r.devRun?.result == 'fail'));

/// Where every in-flight feature is, why, and what to do next (US2) — one
/// answer per feature, without opening any file.
StatusReport buildStatus({
  required List<FeatureRun> runs,
  required List<IssueSummary> openIssues,
  required LockInfo? deviceLock,
  required IssueSummary? mainRegression,
  required int? localApiIssue,
  required String repoUrl,
}) {
  final titles = {for (final i in openIssues) i.number: i.title};
  final features = <FeatureStatus>[];
  for (final r in runs) {
    if (r.state == RunState.released || r.state == RunState.dropped) continue;
    final log = '$repoUrl/blob/${r.branch}/${r.specDir}/PIPELINE.md';
    final v = PipelineView(
        title: titles[r.issue] ?? r.slug, repoUrl: repoUrl, held: _held(r) ? mainRegression?.number : null);
    final b = r.blocked;
    features.add(FeatureStatus(
      r.issue,
      v.title,
      r.stage.name,
      stateText(r, v),
      b == null ? '—' : '${b.reason}${b.detailRef == null ? '' : ' ($log${b.detailRef})'}',
      nextText(r, v),
      log,
    ));
  }
  final started = {for (final r in runs) r.issue};
  final ideas = [
    for (final i in openIssues)
      if (!started.contains(i.number) && i.labels.contains('factory:idea')) i,
  ];
  return StatusReport(mainRegression, lockText(deviceLock), localApiIssue, features, ideas);
}
