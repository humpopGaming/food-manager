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
    allRuns(repoRoot, config).where((r) => r.issue == issue).firstOrNull;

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

/// Stage 1 start: allocate `0NN`, create branch + worktree + spec folder,
/// write the initial state and log. Re-running returns the existing run.
///
/// With [fix], the run is the fix for a `factory:main-regression` issue
/// (research R18): it starts at the code stage with `fix.md` as its brief.
Future<BeginResult> beginRun({
  required String repoRoot,
  required FactoryConfig config,
  required Git git,
  required Issue issue,
  required String repoUrl,
  required Clock clock,
  bool fix = false,
}) async {
  if (fix && !issue.labels.contains(mainRegressionLabel)) {
    throw ArgumentError('issue #${issue.number} is not labelled $mainRegressionLabel, so it is not a fix run');
  }
  final existing = findRun(repoRoot, config, issue.number);
  if (existing != null) return BeginResult(existing, false);

  await git.fetch();
  final n = nextSpecNumber(await git.listTree('origin/main', 'specs/'), await git.remoteBranches());
  final name = '${n.toString().padLeft(3, '0')}-${slugify(issue.title)}';
  final worktree = '${worktreesRoot(repoRoot, config)}/$name';
  await git.addWorktree(worktree, name, from: 'origin/main');

  final stage = fix ? Stage.code : Stage.research;
  final run = FeatureRun(
    issue: issue.number,
    slug: slugify(issue.title),
    specDir: 'specs/$name',
    branch: name,
    worktree: worktree,
    kind: fix ? RunKind.fix : RunKind.feature,
    stage: stage,
  )..addEvent(Event(at: clock.now(), stage: stage, kind: 'started',
      text: '${fix ? 'Fix run' : 'Feature Factory'} started on issue #${issue.number}: ${issue.title}'));
  final dir = specDirOf(run);
  RunStateStore.save(dir, run);
  if (fix) File('$dir/fix.md').writeAsStringSync(_fixBrief(issue));
  File('$dir/PIPELINE.md').writeAsStringSync(renderPipelineMd(run, PipelineView(title: issue.title, repoUrl: repoUrl)));
  return BeginResult(run, true);
}
