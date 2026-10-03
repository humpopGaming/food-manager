import 'run_state.dart';

const statusMarker = '<!-- feature-factory:status -->';
const _maxDetailLines = 40;

/// Everything the renderer needs that is not in [FeatureRun].
class PipelineView {
  final String title;
  final String repoUrl;
  final int cap;
  final String lock;
  final Set<String> files;

  /// The open main-regression issue holding this run, if any.
  final int? held;

  const PipelineView({
    required this.title,
    required this.repoUrl,
    this.cap = 3,
    this.lock = 'not held',
    this.files = const {},
    this.held,
  });

  PipelineView copyWith({int? cap, String? lock, Set<String>? files, int? held}) => PipelineView(
      title: title, repoUrl: repoUrl, cap: cap ?? this.cap, lock: lock ?? this.lock, files: files ?? this.files,
      held: held ?? this.held);
}

String _ts(DateTime d) {
  final u = d.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${u.year}-${two(u.month)}-${two(u.day)} ${two(u.hour)}:${two(u.minute)} UTC';
}

String _cell(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');

String _stageText(FeatureRun r, int cap) {
  final inLoop = r.stage == Stage.fix || r.stage == Stage.review;
  return inLoop && r.fixLoop.round > 0 ? '${r.stage.name} — round ${r.fixLoop.round} of $cap' : r.stage.name;
}

String _stateText(FeatureRun r, PipelineView v) => v.held != null && r.state != RunState.blocked
    ? 'HELD — main has a known regression (#${v.held})'
    : switch (r.state) {
      RunState.running => 'RUNNING',
      RunState.waitingGate => 'WAITING for your decision',
      RunState.waitingMerge => 'WAITING for you to merge',
      RunState.blocked => 'BLOCKED since ${_ts(r.blocked!.since)}',
      RunState.released => 'RELEASED',
      RunState.dropped => 'DROPPED',
    };

/// The State and Next cells, shared with `ff status` so both always agree.
String stateText(FeatureRun r, PipelineView v) => _stateText(r, v);
String nextText(FeatureRun r, PipelineView v) => _next(r, v);

String _why(FeatureRun r) {
  final b = r.blocked;
  if (b == null) return '—';
  return b.detailRef == null ? _cell(b.reason) : '${_cell(b.reason)} ([details](${b.detailRef}))';
}

String _next(FeatureRun r, PipelineView v) {
  final cmd = '`/feature-factory ${r.issue}`';
  if (v.held != null && r.state != RunState.blocked) {
    final fix = 'Fix main first: run `/feature-factory ${v.held}`, then $cmd';
    return r.state == RunState.waitingMerge ? 'Do not merge PR #${r.prNumber} yet. $fix' : fix;
  }
  return switch (r.state) {
    RunState.running => '$cmd resumes it',
    RunState.waitingGate =>
      'Comment `/go`, `/revise <feedback>` or `/drop <reason>` on issue #${r.issue}, then run $cmd',
    RunState.waitingMerge => 'Review and merge PR #${r.prNumber}, then run $cmd',
    RunState.blocked => _cell(r.blocked!.nextAction),
    RunState.released || RunState.dropped => 'Nothing — finished',
  };
}

String _links(FeatureRun r, PipelineView v) {
  final parts = <String>['[issue #${r.issue}](${v.repoUrl}/issues/${r.issue})'];
  if (r.prNumber != null) parts.add('[PR #${r.prNumber}](${v.repoUrl}/pull/${r.prNumber})');
  const docs = [
    ('research', 'market-research.md'),
    ('spec', 'spec.md'),
    ('plan', 'plan.md'),
    ('tasks', 'tasks.md'),
  ];
  for (final (label, file) in docs) {
    if (v.files.contains(file)) parts.add('[$label]($file)');
  }
  return parts.join(' · ');
}

String _statusTable(FeatureRun r, PipelineView v) => '''
| | |
|---|---|
| **Stage** | ${_stageText(r, v.cap)} |
| **State** | ${_stateText(r, v)} |
| **Why** | ${_why(r)} |
| **Next** | ${_next(r, v)} |
| **Device-test lock** | ${_cell(v.lock)} |
| **Links** | ${_links(r, v)} |
''';

String _gates(FeatureRun r) {
  if (r.gates.isEmpty) return 'None yet.\n';
  final b = StringBuffer('| Gate | Decision | By | Notes | Link |\n|---|---|---|---|---|\n');
  for (final g in r.gates) {
    b.writeln('| ${g.gate} | /${g.command} | @${g.author} | ${_cell(g.notes)} | [comment](${g.commentUrl}) |');
  }
  return b.toString();
}

String _findings(FeatureRun r) {
  if (r.fixLoop.findings.isEmpty) return 'No findings yet.\n';
  final b = StringBuffer('| Finding | Source | Triage | Rounds |\n|---|---|---|---|\n');
  for (final f in r.fixLoop.findings) {
    b.writeln('| ${_cell(f.summary)} | ${f.source} | ${f.triage ?? '—'} | ${f.seenInRounds.join(', ')} |');
  }
  return b.toString();
}

String _details(String d) {
  final lines = d.split('\n');
  final shown = lines.take(_maxDetailLines).join('\n');
  final more = lines.length > _maxDetailLines
      ? '\n… ${lines.length - _maxDetailLines} more lines (see the command output)'
      : '';
  return '```text\n$shown$more\n```\n';
}

String _heading(Event e) => '${_ts(e.at)} — ${e.stage.name} · ${e.kind}';

/// The anchor GitHub generates for an event's heading, for `detailRef` links.
String anchorFor(Event e) => _heading(e)
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s_-]', unicode: true), '')
    .replaceAll(' ', '-');

String _timeline(FeatureRun r) {
  final b = StringBuffer();
  for (final e in r.timeline) {
    b.writeln('### ${_heading(e)}');
    b.writeln();
    b.writeln(e.text);
    if (e.details != null) {
      b.writeln();
      b.write(_details(e.details!));
    }
    b.writeln();
  }
  return b.toString().trimRight();
}

String renderPipelineMd(FeatureRun r, PipelineView v) => '''
# Pipeline — #${r.issue} ${v.title}

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

${_statusTable(r, v)}
## Gate decisions

${_gates(r)}
## Fix loop

${_findings(r)}
## Timeline

${_timeline(r)}
''';

String renderStatusComment(FeatureRun r, PipelineView v) => '''
$statusMarker
**Pipeline status** — #${r.issue} ${v.title}

${_statusTable(r, v)}
Full log: [PIPELINE.md](${v.repoUrl}/blob/${r.branch}/${r.specDir}/PIPELINE.md)
''';
