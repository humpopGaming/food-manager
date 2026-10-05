import 'dart:io';

import 'begin.dart';
import 'cli.dart';
import 'config.dart';
import 'git.dart';
import 'github.dart';
import 'labels.dart';
import 'locks.dart';
import 'main_health.dart';
import 'pipeline_md.dart';
import 'run_state.dart';

const _docFiles = ['market-research.md', 'spec.md', 'plan.md', 'tasks.md'];

String lockText(LockInfo? l) {
  if (l == null) return 'not held';
  final since = l.since.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ');
  return 'held by #${l.issue} since $since UTC${l.stale ? ' — STALE, see /feature-factory unlock' : ''}';
}

/// Shared reads and the one write path for a feature run: every state change
/// goes state → PIPELINE.md → status comment → labels, in that order (FR-006).
class RunIO {
  final CliContext ctx;
  final FactoryConfig config;
  final GitHub gh;
  RunIO(this.ctx, this.config, this.gh);

  factory RunIO.load(CliContext ctx, {GitHub? github}) {
    final r = FactoryConfig.load(ctx.repoRoot);
    if (!r.ok) throw ConfigProblems(r.problems);
    return RunIO(ctx, r.config!, github ?? GhCliGitHub(ctx.proc, repoRoot: ctx.repoRoot, dryRun: ctx.dryRun));
  }

  RepoInfo? _repo;
  Future<RepoInfo> repo() async => _repo ??= await gh.repo();

  Future<Locks> locks() async =>
      Locks(await Git(ctx.proc, ctx.repoRoot).commonDir(), ctx.clock, config.staleAfter);

  FeatureRun requireRun(int issue) {
    final run = findRun(ctx.repoRoot, config, issue);
    if (run == null) throw UsageError('no Feature Factory run for issue #$issue — run begin first');
    return run;
  }

  Future<Set<String>> approvers() async =>
      config.approvers.isNotEmpty ? config.approvers.toSet() : {(await repo()).owner};

  /// Whether [run] is held by an open main-regression issue (never a fix run).
  Future<int?> heldBy(FeatureRun run) async {
    if (run.kind == RunKind.fix) return null;
    final atGate3 = run.state == RunState.waitingMerge;
    final waitingForFix = run.stage == Stage.release && run.devRun?.result == 'fail';
    if (!atGate3 && !waitingForFix) return null;
    return (await MainHealth(gh).get())?.number;
  }

  Future<PipelineView> view(FeatureRun run, {String? title}) async {
    final dir = specDirOf(run);
    return PipelineView(
      title: title ?? (await gh.issue(run.issue)).title,
      repoUrl: (await repo()).url,
      cap: config.fixLoopCap,
      lock: lockText((await locks()).show(LockKind.device)),
      files: {for (final f in _docFiles) if (File('$dir/$f').existsSync()) f},
      held: await heldBy(run),
    );
  }

  Future<void> persist(FeatureRun run) async {
    final issue = await gh.issue(run.issue);
    final dir = specDirOf(run);
    final v = await view(run, title: issue.title);
    if (!ctx.dryRun) {
      RunStateStore.save(dir, run);
      File('$dir/PIPELINE.md').writeAsStringSync(renderPipelineMd(run, v));
    }
    final id = await gh.upsertMarkedComment(run.issue, 'status', renderStatusComment(run, v));
    if (id != 0 && run.statusCommentId != id && !ctx.dryRun) {
      run.statusCommentId = id;
      RunStateStore.save(dir, run);
    }
    await gh.setLabels(run.issue, labelsFor(run, issue.labels));
    for (final n in run.batch) {
      await gh.setLabels(n, labelsFor(run, (await gh.issue(n)).labels));
    }
  }

  Event event(Stage stage, String kind, String text, {String? details}) =>
      Event(at: ctx.clock.now(), stage: stage, kind: kind, text: text, details: details);
}
