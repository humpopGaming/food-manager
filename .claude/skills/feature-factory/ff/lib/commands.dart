import 'dart:io';

import 'begin.dart';
import 'cli.dart';
import 'gates.dart';
import 'git.dart';
import 'locks.dart';
import 'next.dart';
import 'run_io.dart';
import 'run_state.dart';
import 'config.dart';
import 'doctor.dart';
import 'github.dart';
import 'setup.dart';

/// `<skill>/templates`, found relative to `<skill>/ff/bin/ff.dart`.
String templatesDir() => '${File.fromUri(Platform.script).parent.parent.parent.path}/templates';

GitHub githubFor(CliContext ctx) => GhCliGitHub(ctx.proc, repoRoot: ctx.repoRoot, dryRun: ctx.dryRun);

/// Loads the config or stops with exit 3.
FactoryConfig requireConfig(CliContext ctx) {
  final r = FactoryConfig.load(ctx.repoRoot);
  if (!r.ok) throw ConfigProblems(r.problems);
  return r.config!;
}

final ffCommands = <String, Command>{
  'doctor': Command('Validate config, tools, auth and labels', (ctx, args) async {
    final config = requireConfig(ctx);
    final report = await Doctor(ctx.repoRoot, config, ctx.proc).run();
    if (!report.ok) throw ConfigProblems(report.problems);
    return CliResult.ok(report.toJson());
  }),
  'setup': Command('Draft the config; with --write, write it plus the issue form and labels',
      (ctx, args) async {
    final r = await runSetup(
      repoRoot: ctx.repoRoot,
      templatesDir: templatesDir(),
      github: githubFor(ctx),
      write: args['write'] as bool,
    );
    return CliResult.ok(r.toJson());
  }, configure: (p) => p.addFlag('write', negatable: false)),
  'begin': Command('Stage 1 start: create worktree, branch, spec folder and run state', (ctx, args) async {
    final config = requireConfig(ctx);
    final gh = githubFor(ctx);
    final issue = await gh.issue(intIssue(args));
    final r = await beginRun(
      repoRoot: ctx.repoRoot,
      config: config,
      git: Git(ctx.proc, ctx.repoRoot),
      issue: issue,
      repoUrl: (await gh.repo()).url,
      clock: ctx.clock,
    );
    return CliResult.ok(r.toJson());
  }),
  'next': Command('Decide what to do now; records a gate /go or /revise before returning', (ctx, args) async {
    final n = intIssue(args);
    final loaded = FactoryConfig.load(ctx.repoRoot);
    if (loaded.problems.any((p) => p.key == 'config')) {
      return CliResult.ok(NextAction('setup-needed', reason: loaded.problems.first.toString()).toJson());
    }
    final io = RunIO.load(ctx);
    return CliResult.ok(await runNext(io, n));
  }),
};

const _gateNumber = {Stage.research: 1, Stage.spec: 2};

/// I/O around [decideNext]: gathers inputs, applies a gate decision, persists.
Future<Map<String, Object?>> runNext(RunIO io, int n) async {
  final issue = await io.gh.issue(n);
  final run = findRun(io.ctx.repoRoot, io.config, n);
  final runLock = (await io.locks()).show(LockKind.run, issue: n);
  final other = runLock != null && runLock.sessionId != io.ctx.sessionId ? runLock : null;

  GateRead? gate;
  PullRequest? pr;
  if (run != null && run.state == RunState.waitingGate) {
    final since = run.timeline.lastWhere((e) => e.kind == 'done',
        orElse: () => run.timeline.last).at;
    gate = readGate(
      comments: issue.comments,
      since: since,
      approvers: await io.approvers(),
      actedOn: {for (final g in run.gates) g.commentId},
    );
  }
  if (run != null && run.state == RunState.waitingMerge && run.prNumber != null) {
    pr = await io.gh.pr(run.prNumber!);
  }

  final action = decideNext(NextInput(
      configOk: true, run: run, issue: issue, gate: gate, otherSession: other, pr: pr));

  if (action.applyGate && run != null && gate?.comment != null) {
    final c = gate!.comment!;
    run.gates.add(GateDecision(
      gate: _gateNumber[run.stage] ?? 0,
      command: gate.decision,
      notes: gate.notes,
      author: c.author,
      commentUrl: c.url,
      commentId: c.id,
      at: io.ctx.clock.now(),
    ));
    run
      ..transition(RunState.running)
      ..addEvent(io.event(run.stage, 'gate', '/${gate.decision} by @${c.author}'
          '${gate.notes.isEmpty ? '' : ': ${gate.notes}'}'))
      ..stage = action.stage!;
    await io.persist(run);
  }
  return {
    ...action.toJson(),
    if (run != null) 'run': {'branch': run.branch, 'worktree': run.worktree, 'specDir': run.specDir},
    'issueTitle': issue.title,
  };
}
