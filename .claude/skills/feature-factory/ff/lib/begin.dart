import 'dart:io';

import 'clock.dart';
import 'config.dart';
import 'git.dart';
import 'github.dart';
import 'labels.dart';
import 'pipeline_md.dart';
import 'run_state.dart';

String slugify(String title) {
  final words = title.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty);
  final out = StringBuffer();
  for (final w in words) {
    final add = out.isEmpty ? w : '-$w';
    if (out.length + add.length > 40) break;
    out.write(add);
  }
  return out.toString();
}

int nextSpecNumber(List<String> specPaths, List<String> branches) {
  final nums = [
    for (final p in specPaths) RegExp(r'specs/(\d{3})-').firstMatch(p)?.group(1),
    for (final b in branches) RegExp(r'^(?:fix/)?(\d{3})-').firstMatch(b)?.group(1),
  ].whereType<String>().map(int.parse);
  return nums.isEmpty ? 1 : nums.reduce((a, b) => a > b ? a : b) + 1;
}

/// Joins and normalises `..`/`.` segments with forward slashes.
String normalizePath(String base, String rel) {
  final parts = <String>[];
  for (final seg in '${base.replaceAll(r'\', '/')}/${rel.replaceAll(r'\', '/')}'.split('/')) {
    if (seg == '..' && parts.isNotEmpty && parts.last.isNotEmpty) {
      parts.removeLast();
    } else if (seg != '.' && !(seg.isEmpty && parts.isNotEmpty)) {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

String worktreesRoot(String repoRoot, FactoryConfig config) => normalizePath(repoRoot, config.worktreesDir);

/// Every run found in the configured worktrees directory.
List<FeatureRun> allRuns(String repoRoot, FactoryConfig config) {
  final dir = Directory(worktreesRoot(repoRoot, config));
  if (!dir.existsSync()) return const [];
  final runs = <FeatureRun>[];
  for (final wt in dir.listSync().whereType<Directory>()) {
    final specs = Directory('${wt.path}/specs');
    if (!specs.existsSync()) continue;
    for (final s in specs.listSync().whereType<Directory>()) {
      final run = RunStateStore.load(s.path);
      if (run != null) runs.add(run);
    }
  }
  runs.sort((a, b) => a.issue.compareTo(b.issue));
  return runs;
}

FeatureRun? findRun(String repoRoot, FactoryConfig config, int issue) =>
    allRuns(repoRoot, config).where((r) => r.allIssues.contains(issue)).firstOrNull;

String specDirOf(FeatureRun run) => '${run.worktree}/${run.specDir}';

class BeginResult {
  final FeatureRun run;
  final bool created;
  BeginResult(this.run, this.created);
  Map<String, Object?> toJson() =>
      {'created': created, 'specDir': run.specDir, 'branch': run.branch, 'worktree': run.worktree};
}

String _fixBrief(Issue issue) => '''
# Fix: ${issue.title}

Issue #${issue.number}. `main` fails the full device suite on dev, so every feature is held
at Gate 3 until this is merged and a later dev build passes. The failing suites are the red
tests: make them pass without weakening them. A flaky test is fixed, not skipped.

## What the dev run reported

${issue.body.trim()}
''';

/// Marker the `bug-triage` skill puts on the first line of its findings
/// comment (contracts/github-surface.md's marked-comment convention, scoped
/// to this skill rather than `feature-factory:*`).
const bugTriageMarker = '<!-- bug-triage:findings -->';

/// The most recent comment carrying [bugTriageMarker], or null if `bug-triage`
/// was never run (shouldn't happen for an issue that reached [bugApprovedLabel],
/// but `beginRun` degrades to the bare issue body rather than crash).
IssueComment? _latestTriageComment(Issue issue) {
  final matches = issue.comments.where((c) => c.body.trimLeft().startsWith(bugTriageMarker));
  return matches.isEmpty ? null : matches.last;
}

String _bugBrief(Issue issue) {
  final triage = _latestTriageComment(issue);
  return '''
# Bug: ${issue.title}

Issue #${issue.number}, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

${issue.body.trim()}

## Triage findings
${triage == null ? '(no bug-triage comment found — work from the issue body above only)' : triage.body.trim()}
''';
}

/// Copies each of [relPaths] from [repoRoot] into [worktree] if present in
/// the main checkout — silently skipped if a path isn't there either (that's
/// a genuine missing-input case for `ff doctor`/`ff device` to catch, not
/// this function's job). Source and destination are both outside git, so
/// this never touches tracked history.
void _copyLocalFiles(String repoRoot, String worktree, List<String> relPaths) {
  for (final rel in relPaths) {
    final src = File('$repoRoot/$rel');
    if (!src.existsSync()) continue;
    final dst = File('$worktree/$rel');
    dst.parent.createSync(recursive: true);
    src.copySync(dst.path);
  }
}

/// Stage 1 start: allocate `0NN`, create branch + worktree + spec folder,
/// write the initial state and log. Re-running returns the existing run.
///
/// [kind] `fix`: the run that fixes a `factory:main-regression` issue
/// (research R18) — requires [mainRegressionLabel], brief is `fix.md` built
/// from the dev run's failure report. [kind] `bug`: an ordinary bug report
/// approved by the maintainer — requires [bugApprovedLabel], brief is also
/// `fix.md` but built from the issue body plus the `bug-triage` comment.
/// Both start at the code stage, skipping research and spec entirely.
Future<BeginResult> beginRun({
  required String repoRoot,
  required FactoryConfig config,
  required Git git,
  required Issue issue,
  required String repoUrl,
  required Clock clock,
  RunKind kind = RunKind.feature,
}) async {
  if (kind == RunKind.fix && !issue.labels.contains(mainRegressionLabel)) {
    throw ArgumentError('issue #${issue.number} is not labelled $mainRegressionLabel, so it is not a fix run');
  }
  if (kind == RunKind.bug && !issue.labels.contains(bugApprovedLabel)) {
    throw ArgumentError('issue #${issue.number} is not labelled $bugApprovedLabel, so it is not an approved bug '
        'run — run the bug-triage skill first, then have the maintainer swap $bugTriagedLabel for '
        '$bugApprovedLabel once they approve the findings');
  }
  final existing = findRun(repoRoot, config, issue.number);
  if (existing != null) return BeginResult(existing, false);

  await git.fetch();
  final n = nextSpecNumber(await git.listTree('origin/main', 'specs/'), await git.remoteBranches());
  final name = '${n.toString().padLeft(3, '0')}-${slugify(issue.title)}';
  final worktree = '${worktreesRoot(repoRoot, config)}/$name';
  await git.addWorktree(worktree, name, from: 'origin/main');
  _copyLocalFiles(repoRoot, worktree, config.deviceLocalFiles);

  final stage = kind == RunKind.feature ? Stage.research : Stage.code;
  final startedLabel = switch (kind) {
    RunKind.feature => 'Feature Factory',
    RunKind.fix => 'Fix run',
    RunKind.bug => 'Bug-fix run',
  };
  final run = FeatureRun(
    issue: issue.number,
    slug: slugify(issue.title),
    specDir: 'specs/$name',
    branch: name,
    worktree: worktree,
    kind: kind,
    stage: stage,
  )..addEvent(Event(at: clock.now(), stage: stage, kind: 'started',
      text: '$startedLabel started on issue #${issue.number}: ${issue.title}'));
  final dir = specDirOf(run);
  RunStateStore.save(dir, run);
  if (kind == RunKind.fix) File('$dir/fix.md').writeAsStringSync(_fixBrief(issue));
  if (kind == RunKind.bug) File('$dir/fix.md').writeAsStringSync(_bugBrief(issue));
  File('$dir/PIPELINE.md').writeAsStringSync(renderPipelineMd(run, PipelineView(title: issue.title, repoUrl: repoUrl)));
  return BeginResult(run, true);
}

/// Every issue number already owned by a run, as its own issue or batched onto another.
Set<int> claimedIssues(List<FeatureRun> runs) => {for (final r in runs) ...r.allIssues};

/// Approved bugs no run owns yet — the queue a batch session drains. Re-read after every bug
/// so one approved mid-session joins the same branch.
Future<List<IssueSummary>> batchQueue({required GitHub gh, required List<FeatureRun> runs}) async {
  final claimed = claimedIssues(runs);
  return [
    for (final i in await gh.openIssues())
      if (i.labels.contains(bugApprovedLabel) && !claimed.contains(i.number)) i,
  ]..sort((a, b) => a.number.compareTo(b.number));
}

/// Puts another approved bug on [run]'s branch: one more commit-per-bug on the same
/// worktree, one shared regression run and PR. Appends the bug's brief to `fix.md`.
void addToBatch({required FeatureRun run, required Issue issue, required List<FeatureRun> runs}) {
  if (run.kind != RunKind.bug) throw ArgumentError('only a bug run takes a batch (run #${run.issue} is ${run.kind.name})');
  if (!issue.labels.contains(bugApprovedLabel)) {
    throw ArgumentError('issue #${issue.number} is not labelled $bugApprovedLabel, so it cannot join the batch');
  }
  if (claimedIssues(runs).contains(issue.number)) {
    throw ArgumentError('issue #${issue.number} already belongs to a run');
  }
  if (run.stage.index > Stage.code.index) {
    throw ArgumentError('run #${run.issue} is past the code stage (${run.stage.name}); '
        'start the new bug as its own run, or add it before verify');
  }
  run.batch.add(issue.number);
  final fix = File('${specDirOf(run)}/fix.md');
  fix.writeAsStringSync('\n---\n\n${_bugBrief(issue)}', mode: FileMode.append);
}
